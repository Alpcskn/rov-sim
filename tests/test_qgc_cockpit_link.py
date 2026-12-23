#!/usr/bin/env python3
"""
ROVLab <-> QGroundControl & BlueOS Cockpit End-to-End MAVLink v2 Verification Suite
Tests everything a real GCS does when connected to an ArduSub ROV:
  1. Vehicle discovery (HEARTBEAT #0), AUTOPILOT_VERSION (#148), Camera (#259/#269)
  2. Full parameter download (~60 ArduSub params) & live two-way PARAM_SET / PARAM_REQUEST_READ
  3. QGC Mission / Fence / Rally sync (#43/#44/#51/#73/#47) & waypoint upload round-trip
  4. Full subsea telemetry audit (#1, #2, #24, #29, #30, #32, #33, #36, #65, #74, #132, #137, #147, #242, #251, #265)
  5. Disarmed QGC Motor Setup individual slider tests (MAV_CMD_DO_MOTOR_TEST #209)
  6. Arming (400) + full ArduSub flight mode matrix (MANUAL, STABILIZE, ALT_HOLD, POSHOLD, SURFTRAK, GUIDED, SURFACE)
  7. Live joystick MANUAL_CONTROL (#69) 6-DoF physical driving & Bar30 depth verification
  8. ArduSub joystick button bitmask execution (BTNn_FUNCTION -> mount, lights, gain)
  9. RC_CHANNELS_OVERRIDE (#70) thrust control & clean release
 10. Gimbal tilt (205), Lumen LED servo (183), Newton Gripper (211) & inspection photo capture (2000)
 11. Guided map target navigation (#84) & SURFACE (9) autonomous ascent
 12. Bar30 depth calibration (#241) & safe disarm (0 CRC errors asserted)
"""

from __future__ import annotations

import argparse
import math
import os
import socket
import struct
import subprocess
import sys
import time
from typing import Any, Dict, List, Optional, Tuple

MAVLINK_STX_V2 = 0xFD
MAV_TYPE_SUBMARINE = 12
MAV_AUTOPILOT_ARDUPILOTMEGA = 3
MAV_MODE_FLAG_SAFETY_ARMED = 128

CRC_EXTRA: Dict[int, int] = {
    0: 50, 1: 124, 2: 137, 11: 89, 20: 214, 21: 159, 22: 220, 23: 168,
    24: 24, 29: 115, 30: 39, 32: 185, 33: 104, 36: 222, 40: 230, 42: 28,
    43: 132, 44: 221, 45: 232, 46: 11, 47: 153, 51: 196, 65: 118, 66: 148,
    69: 243, 70: 124, 73: 38, 74: 20, 75: 158, 76: 152, 77: 143, 84: 143,
    86: 5, 132: 85, 137: 195, 147: 154, 148: 178, 242: 104, 251: 170,
    253: 83, 259: 92, 265: 26, 269: 109,
}

# Commands
MAV_CMD_DO_SET_MODE = 176
MAV_CMD_DO_SET_SERVO = 183
MAV_CMD_DO_MOUNT_CONTROL = 205
MAV_CMD_DO_MOTOR_TEST = 209
MAV_CMD_DO_GRIPPER = 211
MAV_CMD_PREFLIGHT_CALIBRATION = 241
MAV_CMD_COMPONENT_ARM_DISARM = 400
MAV_CMD_REQUEST_AUTOPILOT_CAPABILITIES = 520
MAV_CMD_IMAGE_START_CAPTURE = 2000


def x25_crc(data: bytes, crc_extra: int) -> int:
    crc = 0xFFFF
    for b in data:
        tmp = (b ^ (crc & 0xFF)) & 0xFF
        tmp = (tmp ^ ((tmp << 4) & 0xFF)) & 0xFF
        crc = ((crc >> 8) ^ (tmp << 8) ^ (tmp << 3) ^ (tmp >> 4)) & 0xFFFF
    tmp = (crc_extra ^ (crc & 0xFF)) & 0xFF
    tmp = (tmp ^ ((tmp << 4) & 0xFF)) & 0xFF
    crc = ((crc >> 8) ^ (tmp << 8) ^ (tmp << 3) ^ (tmp >> 4)) & 0xFFFF
    return crc


def pad_bytes(b: bytes, n: int) -> bytes:
    return b + b"\x00" * max(0, n - len(b))


def find_free_udp_port(host: str = "127.0.0.1") -> int:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind((host, 0))
    port = s.getsockname()[1]
    s.close()
    return port


class MockQGClient:
    def __init__(self, target_host: str, target_port: int, listen_port: int) -> None:
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.setblocking(False)
        if os.name == "nt" and hasattr(socket, "SIO_UDP_CONNRESET"):
            try:
                self.sock.ioctl(socket.SIO_UDP_CONNRESET, False)
            except OSError:
                pass
        try:
            self.sock.bind(("0.0.0.0", listen_port))
        except OSError:
            self.sock.bind(("0.0.0.0", 0))
        self.listen_port = self.sock.getsockname()[1]
        self.target: Tuple[str, int] = (target_host, target_port)
        self.seq = 0
        self.sysid = 255
        self.compid = 190
        self.crc_errors = 0
        self.rx_counts: Dict[int, int] = {}
        self.latest: Dict[int, Dict[str, Any]] = {}
        self.named_values: Dict[str, float] = {}
        self.distance_sensors: Dict[int, Dict[str, Any]] = {}
        self.statustexts: List[Tuple[int, str]] = []
        self.acks: List[Tuple[int, int]] = []
        self.params: Dict[str, Dict[str, Any]] = {}
        self.mission_reqs: List[Tuple[int, int]] = []
        self.mission_acks: List[Tuple[int, int]] = []
        self.mission_counts: List[Tuple[int, int]] = []
        self.mission_items_rx: Dict[int, Dict[str, Any]] = {}

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass

    def send_frame(self, msgid: int, payload: bytes) -> None:
        trimmed = len(payload)
        while trimmed > 1 and payload[trimmed - 1] == 0:
            trimmed -= 1
        pay = payload[:trimmed]
        hdr = struct.pack(
            "<BBBBBBBBB",
            len(pay), 0, 0, self.seq & 0xFF, self.sysid, self.compid,
            msgid & 0xFF, (msgid >> 8) & 0xFF, (msgid >> 16) & 0xFF,
        )
        crc = x25_crc(hdr + pay, CRC_EXTRA[msgid])
        frame = bytes([MAVLINK_STX_V2]) + hdr + pay + struct.pack("<H", crc)
        self.seq = (self.seq + 1) & 0xFF
        self.sock.sendto(frame, self.target)

    def send_gcs_heartbeat(self) -> None:
        self.send_frame(0, struct.pack("<IBBBBB", 0, 6, 8, 192, 4, 3))

    def send_command_long(self, cmd: int, p1: float = 0.0, p2: float = 0.0, p3: float = 0.0, p4: float = 0.0, p5: float = 0.0, p6: float = 0.0, p7: float = 0.0) -> None:
        pay = struct.pack("<fffffffHBBB", p1, p2, p3, p4, p5, p6, p7, cmd, 1, 1, 0)
        self.send_frame(76, pay)

    def send_set_mode(self, custom_mode: int) -> None:
        self.send_frame(11, struct.pack("<IBB", custom_mode, 1, 1))

    def send_manual_control(self, x: int = 0, y: int = 0, z: int = 500, r: int = 0, buttons: int = 0) -> None:
        pay = struct.pack("<hhhhHBH Bhh", x, y, z, r, buttons & 0xFFFF, 1, (buttons >> 16) & 0xFFFF, 0, 0, 0)
        self.send_frame(69, pay)

    def send_rc_override(self, ch_pwm: Dict[int, int]) -> None:
        ch = [0] * 18
        for k, v in ch_pwm.items():
            if 1 <= k <= 18:
                ch[k - 1] = v
        pay = struct.pack("<8HBB10H", *(ch[:8] + [1, 1] + ch[8:]))
        self.send_frame(70, pay)

    def send_param_request_list(self) -> None:
        self.send_frame(21, struct.pack("<BB", 1, 1))

    def send_param_request_read(self, name: str, idx: int = -1) -> None:
        nb = name.encode("ascii")[:16].ljust(16, b"\x00")
        self.send_frame(20, struct.pack("<hBB16s", idx, 1, 1, nb))

    def send_param_set(self, name: str, val: float, ptype: int = 9) -> None:
        nb = name.encode("ascii")[:16].ljust(16, b"\x00")
        self.send_frame(23, struct.pack("<fBB16sB", float(val), 1, 1, nb, ptype))

    def send_set_position_target_local_ned(self, north_m: float, east_m: float, down_m: float, yaw_rad: float = 0.0, type_mask: int = 0x05F8) -> None:
        pay = struct.pack(
            "<IfffffffffffHBBB",
            0, north_m, east_m, down_m, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, yaw_rad, 0.0,
            type_mask, 1, 1, 1, # MAV_FRAME_LOCAL_NED
        )
        self.send_frame(84, pay)

    def poll(self, duration_s: float = 0.05) -> None:
        end_t = time.monotonic() + duration_s
        while True:
            got_any = False
            while True:
                try:
                    pkt, addr = self.sock.recvfrom(4096)
                    got_any = True
                except BlockingIOError:
                    break
                except ConnectionResetError:
                    # Windows ICMP Port Unreachable while simulator is still booting
                    break
                if len(pkt) >= 12 and pkt[0] == MAVLINK_STX_V2:
                    plen = pkt[1]
                    if len(pkt) < 12 + plen:
                        continue
                    msgid = pkt[7] | (pkt[8] << 8) | (pkt[9] << 16)
                    crc_rx = struct.unpack_from("<H", pkt, 10 + plen)[0]
                    if msgid in CRC_EXTRA:
                        crc_calc = x25_crc(pkt[1 : 10 + plen], CRC_EXTRA[msgid])
                        if crc_rx != crc_calc:
                            self.crc_errors += 1
                            continue
                    pay = pkt[10 : 10 + plen]
                    compid = pkt[6]
                    self._decode_msg(msgid, compid, pay)
                    # Learn actual simulator bound port if it used an ephemeral port
                    if addr and addr[1] > 0:
                        self.target = (addr[0], addr[1])
            if time.monotonic() >= end_t:
                break
            if not got_any:
                time.sleep(0.01)

    def _decode_msg(self, msgid: int, compid: int, pay: bytes) -> None:
        self.rx_counts[msgid] = self.rx_counts.get(msgid, 0) + 1
        if msgid == 0:
            cmode, mtype, ap, base, st, ver = struct.unpack_from("<IBBBBB", pad_bytes(pay, 9))
            d = {"custom_mode": cmode, "type": mtype, "autopilot": ap, "base_mode": base, "compid": compid, "armed": bool(base & MAV_MODE_FLAG_SAFETY_ARMED)}
            if compid == 1:
                self.latest[0] = d
            else:
                self.latest[10000 + compid] = d
        elif msgid == 1:
            pres, ena, hlt, load, mv, ca, dr, ec, e1, e2, e3, e4, rem = struct.unpack_from("<IIIHHhHHHHHHb", pad_bytes(pay, 31))
            self.latest[1] = {"voltage_v": mv * 0.001, "current_a": ca * 0.01, "battery_pct": rem, "health": hlt}
        elif msgid == 22:
            val, cnt, idx, pid_b, pt = struct.unpack_from("<fHH16sB", pad_bytes(pay, 25))
            pname = pid_b.split(b"\x00", 1)[0].decode("ascii", errors="replace")
            self.params[pname] = {"value": val, "count": cnt, "index": idx, "type": pt}
            self.latest[22] = self.params[pname]
        elif msgid == 29 or msgid == 137:
            tb, pa, pd, temp = struct.unpack_from("<Iffh", pad_bytes(pay, 14))
            self.latest[msgid] = {"press_abs": pa, "press_diff": pd, "temp_c": temp * 0.01, "depth_m": max(0.0, (pa - 1013.25) / 100.5)}
        elif msgid == 30:
            tb, r, p, y, rs, ps, ys = struct.unpack_from("<Iffffff", pad_bytes(pay, 28))
            self.latest[30] = {"roll": r, "pitch": p, "yaw": y}
        elif msgid == 32:
            tb, x, y, z, vx, vy, vz = struct.unpack_from("<Iffffff", pad_bytes(pay, 28))
            self.latest[32] = {"north": x, "east": y, "down": z, "vx": vx, "vy": vy, "vz": vz}
        elif msgid == 33:
            tb, lat, lon, alt, ralt, vx, vy, vz, hdg = struct.unpack_from("<IiiiihhhH", pad_bytes(pay, 28))
            self.latest[33] = {"lat": lat, "lon": lon, "alt_mm": alt, "hdg_deg": hdg * 0.01}
        elif msgid == 36:
            vals = struct.unpack_from("<I8HB8H", pad_bytes(pay, 37))
            self.latest[36] = {"servos": list(vals[1:9]) + list(vals[10:18])}
        elif msgid == 44:
            cnt, ts, tc, mt = struct.unpack_from("<HBBB", pad_bytes(pay, 5))
            self.mission_counts.append((mt, cnt))
        elif msgid == 47:
            ts, tc, typ, mt = struct.unpack_from("<BBBB", pad_bytes(pay, 4))
            self.mission_acks.append((mt, typ))
        elif msgid == 51:
            seq, ts, tc, mt = struct.unpack_from("<HBBB", pad_bytes(pay, 5))
            self.mission_reqs.append((mt, seq))
        elif msgid == 65:
            vals = struct.unpack_from("<I18HBB", pad_bytes(pay, 42))
            self.latest[65] = {"ch": list(vals[1:19]), "chancount": vals[19]}
        elif msgid == 73:
            p1, p2, p3, p4, x, y, z, seq, cmd, ts, tc, fr, cur, ac, mt = struct.unpack_from("<ffffiifHHBBBBBB", pad_bytes(pay, 38))
            self.mission_items_rx[seq] = {"seq": seq, "command": cmd, "x": x, "y": y, "z": z, "mtype": mt}
        elif msgid == 74:
            asp, gsp, alt, clm, hdg, thr = struct.unpack_from("<ffffhH", pad_bytes(pay, 20))
            self.latest[74] = {"groundspeed": gsp, "alt": alt, "depth_m": -alt, "heading": hdg, "throttle": thr}
        elif msgid == 77:
            cmd, res = struct.unpack_from("<HB", pad_bytes(pay, 3))
            self.acks.append((cmd, res))
        elif msgid == 132:
            tb, mn, mx, cur, typ, sid, ori, cov = struct.unpack_from("<IHHHBBBB", pad_bytes(pay, 14))
            self.distance_sensors[sid] = {"dist_m": cur * 0.01, "orient": ori}
            self.latest[132] = self.distance_sensors[sid]
        elif msgid == 147:
            mc, ec, temp, *rest = struct.unpack_from("<iih10HhBBBb", pad_bytes(pay, 36))
            self.latest[147] = {"mah": mc, "remaining": rest[-1], "voltages_v": [v * 0.001 for v in rest[:4]]}
        elif msgid == 148:
            caps, uid, sw = struct.unpack_from("<QQI", pad_bytes(pay, 20))
            self.latest[148] = {"caps": caps, "uid": uid, "sw_ver": sw}
        elif msgid == 251:
            tb, val, nb = struct.unpack_from("<If10s", pad_bytes(pay, 18))
            name = nb.split(b"\x00", 1)[0].decode("ascii", errors="replace")
            self.named_values[name] = val
            self.latest[251] = dict(self.named_values)
        elif msgid == 253:
            sev, tb = struct.unpack_from("<B50s", pad_bytes(pay, 51))
            txt = tb.split(b"\x00", 1)[0].decode("utf-8", errors="replace")
            self.statustexts.append((sev, txt))
        elif msgid == 265:
            tb, r, p, y = struct.unpack_from("<Ifff", pad_bytes(pay, 16))
            self.latest[265] = {"roll": r, "pitch": p, "yaw": y}
        else:
            self.latest[msgid] = {"len": len(pay)}

    def wait_for_ack(self, cmd: int, timeout: float = 2.0) -> Optional[int]:
        t0 = time.monotonic()
        while time.monotonic() - t0 < timeout:
            for i, (c, r) in enumerate(self.acks):
                if c == cmd:
                    del self.acks[i]
                    return r
            self.poll(0.03)
        return None

    def wait_for_condition(self, fn, timeout: float = 3.0, step_fn=None) -> bool:
        t0 = time.monotonic()
        while time.monotonic() - t0 < timeout:
            if step_fn:
                step_fn()
            self.poll(0.05)
            if fn():
                return True
        return False


def run_suite(gcs: MockQGClient) -> int:
    passed = 0
    failed = 0

    def check(cond: bool, label: str, detail: str = "") -> None:
        nonlocal passed, failed
        if cond:
            passed += 1
            print(f"[PASS] {label}" + (f" ({detail})" if detail else ""))
        else:
            failed += 1
            print(f"[FAIL] {label}" + (f" ({detail})" if detail else ""), file=sys.stderr)

    print("=== ROVLab <-> QGroundControl & BlueOS Cockpit Integration Test (12 Stages) ===")

    # 1) Discovery & Capabilities & Camera
    ok_hb = gcs.wait_for_condition(lambda: 0 in gcs.latest, timeout=8.0, step_fn=gcs.send_gcs_heartbeat)
    hb = gcs.latest.get(0, {})
    check(ok_hb and hb.get("type") == MAV_TYPE_SUBMARINE and hb.get("autopilot") == MAV_AUTOPILOT_ARDUPILOTMEGA,
          "Stage 1a: Vehicle discovery HEARTBEAT (MAV_TYPE_SUBMARINE=12, ARDUPILOTMEGA=3)")

    gcs.acks.clear()
    gcs.send_command_long(MAV_CMD_REQUEST_AUTOPILOT_CAPABILITIES, 1.0)
    ack_cap = gcs.wait_for_ack(MAV_CMD_REQUEST_AUTOPILOT_CAPABILITIES, 2.0)
    ok_ver = gcs.wait_for_condition(lambda: 148 in gcs.latest and 259 in gcs.latest and 269 in gcs.latest, timeout=3.0)
    check(ack_cap == 0 and ok_ver, "Stage 1b: AUTOPILOT_VERSION (#148) & Camera Protocol (#259/#269) received")

    # 2) Full Parameter Download & Live Editing
    gcs.params.clear()
    gcs.send_param_request_list()
    ok_plist = gcs.wait_for_condition(
        lambda: len(gcs.params) >= 55 and len(gcs.params) >= next(iter(gcs.params.values())).get("count", 999),
        timeout=5.0,
    )
    p_cnt = len(gcs.params)
    check(ok_plist and "MOT_1_DIRECTION" in gcs.params and "BTN0_FUNCTION" in gcs.params,
          "Stage 2a: Full ArduSub parameter table downloaded", f"params={p_cnt}")

    gcs.send_param_set("MOT_1_DIRECTION", -1.0, 2)
    gcs.send_param_set("JS_GAIN_DEFAULT", 0.50, 9)
    gcs.send_param_set("PSC_POSZ_P", 2.10, 9)
    ok_pset = gcs.wait_for_condition(
        lambda: abs(gcs.params.get("MOT_1_DIRECTION", {}).get("value", 0.0) + 1.0) < 0.01
        and abs(gcs.params.get("JS_GAIN_DEFAULT", {}).get("value", 0.0) - 0.50) < 0.02
        and abs(gcs.params.get("PSC_POSZ_P", {}).get("value", 0.0) - 2.10) < 0.02,
        timeout=2.0,
    )
    check(ok_pset, "Stage 2b: PARAM_SET updates MOT_1_DIRECTION=-1, JS_GAIN_DEFAULT=0.50, PSC_POSZ_P=2.10 live")
    # Restore defaults & verify PARAM_REQUEST_READ
    gcs.send_param_set("MOT_1_DIRECTION", 1.0, 2)
    gcs.send_param_set("JS_GAIN_DEFAULT", 0.75, 9)
    gcs.send_param_set("PSC_POSZ_P", 1.38, 9)
    gcs.params.pop("MOT_1_DIRECTION", None)
    gcs.send_param_request_read("MOT_1_DIRECTION")
    ok_pread = gcs.wait_for_condition(lambda: abs(gcs.params.get("MOT_1_DIRECTION", {}).get("value", 0.0) - 1.0) < 0.01, timeout=1.5)
    check(ok_pread, "Stage 2c: PARAM_REQUEST_READ verifies restored MOT_1_DIRECTION=1")

    # 3) Mission / Fence / Rally Sync & Waypoint Upload
    gcs.mission_counts.clear()
    for mt in (0, 1, 2):
        gcs.send_frame(43, struct.pack("<BBB", 1, 1, mt))
    ok_mcount = gcs.wait_for_condition(lambda: len(gcs.mission_counts) >= 3, timeout=2.5)
    check(ok_mcount, "Stage 3a: QGC Mission/Fence/Rally list sync returns MISSION_COUNT for types 0,1,2")

    gcs.mission_reqs.clear()
    gcs.mission_acks.clear()
    gcs.send_frame(44, struct.pack("<HBBB", 2, 1, 1, 0)) # Upload 2 WPs
    ok_req0 = gcs.wait_for_condition(lambda: (0, 0) in gcs.mission_reqs, timeout=1.5)
    if ok_req0:
        gcs.send_frame(73, struct.pack("<ffffiifHHBBBBBB", 0, 0, 0, 0, int(36.19505e7), int(29.63802e7), -3.5, 0, 16, 1, 1, 3, 1, 1, 0))
    ok_req1 = gcs.wait_for_condition(lambda: (0, 1) in gcs.mission_reqs, timeout=1.5)
    if ok_req1:
        gcs.send_frame(73, struct.pack("<ffffiifHHBBBBBB", 0, 0, 0, 0, int(36.19510e7), int(29.63805e7), -4.5, 1, 16, 1, 1, 3, 0, 1, 0))
    ok_mack = gcs.wait_for_condition(lambda: (0, 0) in gcs.mission_acks, timeout=1.5)
    gcs.mission_items_rx.clear()
    gcs.send_frame(51, struct.pack("<HBBB", 1, 1, 1, 0)) # Download WP #1
    ok_mrx = gcs.wait_for_condition(lambda: 1 in gcs.mission_items_rx and abs(gcs.mission_items_rx[1]["z"] + 4.5) < 0.01, timeout=1.5)
    check(ok_req0 and ok_req1 and ok_mack and ok_mrx, "Stage 3b: QGC 2-Waypoint mission upload & download round-trip verified")

    # 4) Subsea Telemetry Audit
    ok_tel = gcs.wait_for_condition(
        lambda: all(m in gcs.latest for m in (1, 2, 24, 29, 30, 32, 33, 36, 65, 74, 132, 137, 147, 242, 251, 265)),
        timeout=3.0,
    )
    p2 = gcs.latest.get(137, {})
    check(ok_tel and p2.get("press_abs", 0.0) > 1100.0 and 0 in gcs.distance_sensors and 1 in gcs.distance_sensors,
          "Stage 4: All 16 ArduSub telemetry messages + Bar30 (>1100 hPa) + Ping1D/Forward Distance live",
          f"P2={p2.get('press_abs', 0.0):.1f}hPa")

    # 5) Disarmed QGC Motor Test
    gcs.acks.clear()
    gcs.send_command_long(MAV_CMD_COMPONENT_ARM_DISARM, 0.0)
    ack_dis = gcs.wait_for_ack(MAV_CMD_COMPONENT_ARM_DISARM, 2.0)
    ok_dis_hb = gcs.wait_for_condition(lambda: not gcs.latest.get(0, {}).get("armed", True), timeout=2.0)
    gcs.acks.clear()
    gcs.send_command_long(MAV_CMD_DO_MOTOR_TEST, 1.0, 1.0, 1740.0, 1.5) # Motor 1 PWM 1740us while disarmed!
    ack_mt1 = gcs.wait_for_ack(MAV_CMD_DO_MOTOR_TEST, 2.0)
    ok_mt1 = gcs.wait_for_condition(
        lambda: gcs.latest.get(36, {}).get("servos", [1500]*8)[0] > 1650
        and abs(gcs.latest.get(36, {}).get("servos", [1500]*8)[1] - 1500) <= 10,
        timeout=2.0,
    )
    m1_pwm = gcs.latest.get(36, {}).get("servos", [1500]*8)[0]
    gcs.send_command_long(MAV_CMD_DO_MOTOR_TEST, 1.0, 0.0, 0.0, 0.0) # Stop test
    check(ack_dis == 0 and ok_dis_hb and ack_mt1 == 0 and ok_mt1,
          "Stage 5: Disarmed QGC Motor Slider Test spins M1 cleanly while M2 stays neutral", f"M1={m1_pwm}us")

    # 6) Arm & Mode Matrix
    gcs.acks.clear()
    gcs.send_command_long(MAV_CMD_COMPONENT_ARM_DISARM, 1.0)
    ack_arm = gcs.wait_for_ack(MAV_CMD_COMPONENT_ARM_DISARM, 2.0)
    ok_arm_hb = gcs.wait_for_condition(lambda: gcs.latest.get(0, {}).get("armed", False), timeout=2.0)

    mode_ok = True
    for cm, lbl in [(19, "MANUAL"), (0, "STABILIZE"), (16, "POSHOLD"), (21, "SURFTRAK"), (2, "ALT_HOLD")]:
        gcs.send_set_mode(cm)
        if not gcs.wait_for_condition(lambda c=cm: gcs.latest.get(0, {}).get("custom_mode") == c, timeout=2.0):
            mode_ok = False
            print(f"  [!] Failed mode switch to {lbl} ({cm})", file=sys.stderr)
    check(ack_arm == 0 and ok_arm_hb and mode_ok, "Stage 6: Vehicle ARMED & all ArduSub modes (MANUAL/STABILIZE/POSHOLD/SURFTRAK/ALT_HOLD) verified")

    # 7) Live Joystick MANUAL_CONTROL (#69) 6-DoF Driving
    ned0 = gcs.latest.get(32, {})
    d0 = ned0.get("down", 2.2)
    t0 = time.monotonic()
    while time.monotonic() - t0 < 1.35:
        gcs.send_manual_control(0, 0, 150, 0, 0) # Dive deeper!
        gcs.poll(0.05)
    d1 = gcs.latest.get(32, {}).get("down", d0)
    p2_after = gcs.latest.get(137, {}).get("press_abs", 0.0)

    n0 = gcs.latest.get(32, {}).get("north", 0.0)
    e0 = gcs.latest.get(32, {}).get("east", 0.0)
    hdg0 = gcs.latest.get(74, {}).get("heading", 0)
    t1 = time.monotonic()
    while time.monotonic() - t1 < 1.35:
        gcs.send_manual_control(850, 0, 500, 450, 0) # Surge + Yaw!
        gcs.poll(0.05)
    n1 = gcs.latest.get(32, {}).get("north", n0)
    e1 = gcs.latest.get(32, {}).get("east", e0)
    hdg1 = gcs.latest.get(74, {}).get("heading", hdg0)
    horiz_dist = math.hypot(n1 - n0, e1 - e0)
    hdg_delta = abs(((hdg1 - hdg0 + 180) % 360) - 180)
    check((d1 - d0) > 0.45 and horiz_dist > 0.45 and hdg_delta > 12.0,
          "Stage 7: MANUAL_CONTROL (#69) physically dives, surges forward & yaws ROV",
          f"dDepth=+{d1-d0:.2f}m, dist={horiz_dist:.2f}m, dYaw={hdg_delta:.0f}deg, Bar30={p2_after:.1f}hPa")

    # 8) Joystick Buttons (BTN12=Mount Down, BTN13=Gain Dec)
    tilt_before = gcs.named_values.get("CamTilt", -5.0)
    gain_before = gcs.named_values.get("PilotGain", 0.75)
    gcs.send_manual_control(0, 0, 500, 0, (1 << 12) | (1 << 13))
    ok_btn = gcs.wait_for_condition(
        lambda: gcs.named_values.get("CamTilt", tilt_before) < tilt_before - 2.0
        and gcs.named_values.get("PilotGain", gain_before) < gain_before - 0.1,
        timeout=2.0,
        step_fn=lambda: gcs.send_manual_control(0, 0, 500, 0, 0),
    )
    check(ok_btn, "Stage 8: MANUAL_CONTROL button bitmask executes BTNn_FUNCTION (Camera Tilt & Pilot Gain)")

    # Wait 0.8s so manual_override_active expires cleanly before RC_CHANNELS_OVERRIDE test
    time.sleep(0.80)
    gcs.poll(0.05)

    # 9) RC_CHANNELS_OVERRIDE (#70)
    gcs.send_rc_override({5: 1780, 6: 1620})
    ok_rc = gcs.wait_for_condition(
        lambda: gcs.latest.get(65, {}).get("ch", [1500]*6)[4] == 1780
        and max(gcs.latest.get(36, {}).get("servos", [1500]*4)[:4]) > 1540,
        timeout=1.5,
    )
    gcs.send_rc_override({1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0})
    check(ok_rc, "Stage 9: RC_CHANNELS_OVERRIDE (#70) drives thrusters & releases cleanly")

    # 10) Auxiliary Controls: Mount, Lights Servo, Gripper & Photo Capture
    gcs.acks.clear()
    gcs.send_command_long(MAV_CMD_DO_MOUNT_CONTROL, -28.0, 0.0, 0.0, 0.0, 0.0, 0.0, 2.0)
    ack_mnt = gcs.wait_for_ack(MAV_CMD_DO_MOUNT_CONTROL, 1.5)
    ok_mnt = gcs.wait_for_condition(lambda: abs(gcs.latest.get(265, {}).get("pitch", 0.0) + 28.0) < 2.0, timeout=1.5)

    gcs.send_command_long(MAV_CMD_DO_SET_SERVO, 9.0, 1300.0)
    ack_srv = gcs.wait_for_ack(MAV_CMD_DO_SET_SERVO, 1.5)
    ok_lgt = gcs.wait_for_condition(lambda: abs(gcs.named_values.get("Lights1", -1.0) - 0.25) < 0.05, timeout=1.5)

    gcs.send_command_long(MAV_CMD_DO_GRIPPER, 1.0, 1.0) # Grab / close
    ack_grp = gcs.wait_for_ack(MAV_CMD_DO_GRIPPER, 1.5)
    ok_grp = gcs.wait_for_condition(lambda: gcs.latest.get(36, {}).get("servos", [1500]*12)[9] >= 1800, timeout=1.5)
    gcs.send_command_long(MAV_CMD_DO_GRIPPER, 1.0, 0.0) # Open / release

    gcs.send_command_long(MAV_CMD_IMAGE_START_CAPTURE, 0.0, 0.0, 1.0)
    ack_cam = gcs.wait_for_ack(MAV_CMD_IMAGE_START_CAPTURE, 1.5)
    check(ack_mnt == 0 and ok_mnt and ack_srv == 0 and ok_lgt and ack_grp == 0 and ok_grp and ack_cam == 0,
          "Stage 10: Gimbal Mount (-28deg), Lumen LEDs (25%), Newton Gripper & Photo Capture verified")

    # 11) GUIDED Map Target & SURFACE Autonomous Ascent
    cur_ned = gcs.latest.get(32, {})
    tgt_n = cur_ned.get("north", 0.0) + 4.0
    tgt_e = cur_ned.get("east", 0.0) + 1.5
    tgt_d = 4.5
    d_start_wp = math.hypot(tgt_n - cur_ned.get("north", 0.0), tgt_e - cur_ned.get("east", 0.0))
    gcs.send_set_position_target_local_ned(tgt_n, tgt_e, tgt_d)
    ok_gmode = gcs.wait_for_condition(lambda: gcs.latest.get(0, {}).get("custom_mode") == 4, timeout=2.0)
    time.sleep(1.5)
    gcs.poll(0.1)
    after_g = gcs.latest.get(32, {})
    d_end_wp = math.hypot(tgt_n - after_g.get("north", 0.0), tgt_e - after_g.get("east", 0.0))

    d_before_surf = after_g.get("down", 4.5)
    gcs.send_set_mode(9) # SURFACE
    ok_smode = gcs.wait_for_condition(lambda: gcs.latest.get(0, {}).get("custom_mode") == 9, timeout=2.0)
    time.sleep(1.5)
    gcs.poll(0.1)
    d_after_surf = gcs.latest.get(32, {}).get("down", d_before_surf)
    check(ok_gmode and d_end_wp < d_start_wp - 0.50 and ok_smode and d_after_surf < d_before_surf - 0.40,
          "Stage 11: GUIDED map target approaches WP & SURFACE (9) autonomously ascends",
          f"wpDist={d_start_wp:.2f}m->{d_end_wp:.2f}m, surfDepth={d_before_surf:.2f}m->{d_after_surf:.2f}m")

    # 12) Preflight Calibration, Safe Disarm & CRC Audit
    gcs.statustexts.clear()
    gcs.send_command_long(MAV_CMD_PREFLIGHT_CALIBRATION, 0.0, 0.0, 1.0)
    ack_cal = gcs.wait_for_ack(MAV_CMD_PREFLIGHT_CALIBRATION, 1.5)
    ok_cal_msg = gcs.wait_for_condition(lambda: any("Calibration" in s[1] for s in gcs.statustexts), timeout=1.5)

    gcs.send_command_long(MAV_CMD_COMPONENT_ARM_DISARM, 0.0)
    ack_final_dis = gcs.wait_for_ack(MAV_CMD_COMPONENT_ARM_DISARM, 1.5)
    ok_final_pwm = gcs.wait_for_condition(
        lambda: not gcs.latest.get(0, {}).get("armed", True)
        and all(abs(p - 1500) <= 15 for p in gcs.latest.get(36, {}).get("servos", [1500]*8)[:8]),
        timeout=2.0,
    )
    check(ack_cal == 0 and ok_cal_msg and ack_final_dis == 0 and ok_final_pwm and gcs.crc_errors == 0,
          "Stage 12: Preflight calibration ACK, safe disarm (thrusters 1500us) & 0 CRC errors",
          f"rx_msgs={sum(gcs.rx_counts.values())}, crc_errors={gcs.crc_errors}")

    print(f"=== QGC/Cockpit Summary: {passed}/{passed+failed} PASSED, CRC Errors={gcs.crc_errors} ===")
    return 0 if failed == 0 else 1


def main() -> int:
    ap = argparse.ArgumentParser(description="ROVLab QGC & BlueOS Cockpit MAVLink v2 End-to-End Test")
    ap.add_argument("--spawn-sim", action="store_true", help="Spawn headless ROVLab Godot simulator for isolated testing")
    ap.add_argument("--host", default="127.0.0.1", help="ROVLab host IP")
    ap.add_argument("--sim-port", type=int, default=14555, help="Simulator UDP bind port")
    ap.add_argument("--listen-port", type=int, default=14550, help="Local GCS UDP listen port")
    args = ap.parse_args()

    proj_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    sim_proc: Optional[subprocess.Popen] = None

    listen_port = args.listen_port
    sim_port = args.sim_port
    if args.spawn_sim:
        listen_port = find_free_udp_port("127.0.0.1")
        sim_port = find_free_udp_port("127.0.0.1")

    gcs = MockQGClient(args.host, sim_port, listen_port)
    try:
        if args.spawn_sim:
            godot_exe = os.path.join(proj_dir, "tools", "Godot_v4.3-stable_win64_console.exe")
            appdata_dir = os.path.join(proj_dir, "tools", "appdata")
            os.makedirs(appdata_dir, exist_ok=True)
            env = os.environ.copy()
            env["APPDATA"] = appdata_dir
            cmd = [
                godot_exe, "--headless", "--path", proj_dir, "--",
                f"--mavlink-target=127.0.0.1:{gcs.listen_port}",
                f"--mavlink-bind={sim_port}",
            ]
            print(f"[INFO] Spawning headless ROVLab simulator (GCS UDP {gcs.listen_port} <-> Sim UDP {sim_port})...")
            sim_proc = subprocess.Popen(cmd, cwd=proj_dir, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)

        return run_suite(gcs)
    finally:
        gcs.close()
        if sim_proc is not None:
            sim_proc.terminate()
            try:
                sim_proc.wait(timeout=4.0)
            except subprocess.TimeoutExpired:
                sim_proc.kill()


if __name__ == "__main__":
    sys.exit(main())
