#!/usr/bin/env python3
"""
ROVLab v3 Pixhawk & ArduSub Firmware / Parameter / Log Analyzer (Zero Dependencies!)

Supports:
  1) .param / .parm  — QGroundControl 5-col TSV & MissionPlanner CSV
  2) .hex            — Intel HEX (STM32 Pixhawk flash image -> ARM Thumb-2 + VFPv4 scanner)
  3) .apj            — ArduPilot JSON (Base64 + zlib firmware -> ARM Thumb-2 + VFPv4 scanner)
  4) .bin / .BIN     — Auto-detects DataFlash Binary Log (0xA3 0x95 FMT/PARM/MSG)
                       vs Raw ARM Cortex-M STM32 Flash Image (vector table + setup_motors scanner)
  5) .cpp / .lua     — ArduSub AP_Motors6DOF.cpp (add_motor_raw_6dof) & Lua scripting matrices

Usage:
    python scripts/tools/ardusub_firmware_analyzer.py <input_file> [--param <extra.param>] [--out <result.json>]
"""

import base64
import json
import math
import os
import re
import struct
import sys
import zlib
from typing import Any, Dict, List, Optional, Tuple


# ---------------------------------------------------------------------------
# Official ArduSub Standard Frame Matrix Table (AP_Motors6DOF.cpp)
# Columns per motor: [roll, pitch, yaw, throttle, forward, lateral]
# ---------------------------------------------------------------------------
ARDUSUB_FRAME_NAMES: Dict[int, str] = {
    0: "BlueROV1 (6 Motor)",
    1: "Vectored (BlueROV2 Standart 6 Motor)",
    2: "Vectored-6DOF (BlueROV2 Heavy 8 Motor)",
    3: "Vectored-6DOF-90 (8 Motor)",
    4: "SimpleROV-3 (3 Motor)",
    5: "SimpleROV-4 (4 Motor)",
    6: "SimpleROV-5 (5 Motor)",
    7: "CUSTOM (Özel Derleme Matrisi)",
}

ARDUSUB_STANDARD_MATRICES: Dict[int, List[List[float]]] = {
    # 0: BlueROV1 (6 motors: 3 horizontal + 3 vertical)
    0: [
        [0.0, 0.0, 0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 0.0, 1.0, 0.0, 0.0],
        [0.0, 1.0, 0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 1.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, -1.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, 0.0, 0.0, 0.0, 1.0],
    ],
    # 1: Vectored (BlueROV2 Standard 6-motor: M1..M4 45-deg horiz, M5..M6 vert)
    1: [
        [0.0, 0.0, 1.0, 0.0, -1.0, 1.0],    # M1 Front-Right
        [0.0, 0.0, -1.0, 0.0, -1.0, -1.0],  # M2 Front-Left
        [0.0, 0.0, -1.0, 0.0, 1.0, 1.0],    # M3 Rear-Right
        [0.0, 0.0, 1.0, 0.0, 1.0, -1.0],    # M4 Rear-Left
        [1.0, 0.0, 0.0, -1.0, 0.0, 0.0],    # M5 Right Vertical
        [-1.0, 0.0, 0.0, -1.0, 0.0, 0.0],   # M6 Left Vertical
    ],
    # 2: Vectored-6DOF (BlueROV2 Heavy 8-motor: M1..M4 45-deg horiz, M5..M8 vert)
    2: [
        [0.0, 0.0, 1.0, 0.0, -1.0, 1.0],    # M1 Front-Right
        [0.0, 0.0, -1.0, 0.0, -1.0, -1.0],  # M2 Front-Left
        [0.0, 0.0, -1.0, 0.0, 1.0, 1.0],    # M3 Rear-Right
        [0.0, 0.0, 1.0, 0.0, 1.0, -1.0],    # M4 Rear-Left
        [1.0, -1.0, 0.0, -1.0, 0.0, 0.0],   # M5 Front-Right Vertical
        [-1.0, -1.0, 0.0, -1.0, 0.0, 0.0],  # M6 Front-Left Vertical
        [1.0, 1.0, 0.0, -1.0, 0.0, 0.0],    # M7 Rear-Right Vertical
        [-1.0, 1.0, 0.0, -1.0, 0.0, 0.0],   # M8 Rear-Left Vertical
    ],
    # 3: Vectored-6DOF-90 (8-motor 90-deg horiz + 4 vert)
    3: [
        [1.0, 1.0, 0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 1.0, 0.0, 1.0, 0.0],
        [1.0, -1.0, 0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 0.0, 0.0, 0.0, 1.0],
        [-1.0, 1.0, 0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, -1.0, 0.0, 1.0, 0.0],
        [-1.0, -1.0, 0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 0.0, 0.0, 0.0, -1.0],
    ],
    # 4: SimpleROV-3
    4: [
        [0.0, 0.0, -1.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, 1.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, 0.0, 1.0, 0.0, 0.0],
    ],
    # 5: SimpleROV-4
    5: [
        [0.0, 0.0, -1.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, 1.0, 0.0, 1.0, 0.0],
        [1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
        [-1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
    ],
    # 6: SimpleROV-5
    6: [
        [0.0, 0.0, -1.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, 1.0, 0.0, 1.0, 0.0],
        [1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
        [-1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 0.0, 0.0, 0.0, 1.0],
    ],
}

# SERVO_FUNCTION values for motors in ArduPilot:
# 33..40 => Motor 1..8 ; 82..85 => Motor 9..12
def servo_func_to_motor_num(func_id: int) -> int:
    if 33 <= func_id <= 40:
        return func_id - 32
    if 82 <= func_id <= 85:
        return func_id - 73
    return 0


# ---------------------------------------------------------------------------
# 1) .param / .parm Parser (QGC TSV + MissionPlanner CSV)
# ---------------------------------------------------------------------------
def parse_param_text(text: str) -> Dict[str, float]:
    params: Dict[str, float] = {}
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or line.startswith("//") or line.startswith(";"):
            continue
        # QGC 5-column TSV: sysid \t compid \t NAME \t VALUE \t TYPE
        if "\t" in line:
            cols = [c.strip() for c in line.split("\t") if c.strip() != ""]
            if len(cols) >= 4:
                name = cols[2].upper()
                try:
                    params[name] = float(cols[3])
                    continue
                except ValueError:
                    pass
            elif len(cols) >= 2:
                name = cols[0].upper()
                try:
                    params[name] = float(cols[1])
                    continue
                except ValueError:
                    pass
        # MissionPlanner CSV: NAME,VALUE
        if "," in line:
            cols = [c.strip() for c in line.split(",")]
            if len(cols) >= 2:
                name = cols[0].upper()
                try:
                    params[name] = float(cols[1])
                    continue
                except ValueError:
                    pass
        # Whitespace separated: NAME VALUE
        parts = line.split()
        if len(parts) >= 2:
            # Handle space-delimited QGC format (5 cols)
            if len(parts) >= 4 and parts[0].isdigit() and parts[1].isdigit():
                try:
                    params[parts[2].upper()] = float(parts[3])
                    continue
                except ValueError:
                    pass
            try:
                params[parts[0].upper()] = float(parts[1])
            except ValueError:
                pass
    return params


def summarize_params(params: Dict[str, float]) -> Dict[str, Any]:
    frame_cfg = int(round(params["FRAME_CONFIG"])) if "FRAME_CONFIG" in params else -1
    mot_directions: Dict[str, int] = {}
    for k in range(1, 13):
        key = f"MOT_{k}_DIRECTION"
        if key in params:
            mot_directions[str(k)] = -1 if float(params[key]) < 0.0 else 1

    servo_functions: Dict[str, int] = {}
    servo_reversed: Dict[str, int] = {}
    servo_limits: Dict[str, Dict[str, float]] = {}
    for ch in range(1, 17):
        fk = f"SERVO{ch}_FUNCTION"
        if fk in params:
            servo_functions[str(ch)] = int(round(params[fk]))
        rk = f"SERVO{ch}_REVERSED"
        if rk in params:
            servo_reversed[str(ch)] = 1 if float(params[rk]) >= 0.5 else 0
        lims: Dict[str, float] = {}
        for suf in ("MIN", "MAX", "TRIM"):
            sk = f"SERVO{ch}_{suf}"
            if sk in params:
                lims[suf.lower()] = float(params[sk])
        if lims:
            servo_limits[str(ch)] = lims

    pid_params: Dict[str, float] = {}
    joystick_params: Dict[str, float] = {}
    battery_fs_params: Dict[str, float] = {}
    for k, v in params.items():
        if k.startswith(("ATC_", "PSC_", "MOT_THST_", "PILOT_SPEED")):
            pid_params[k] = v
        elif k.startswith(("JS_", "BTN")):
            joystick_params[k] = v
        elif k.startswith(("BATT_", "FS_", "LEAK")):
            battery_fs_params[k] = v

    return {
        "frame_config": frame_cfg,
        "frame_name": ARDUSUB_FRAME_NAMES.get(frame_cfg, f"Bilinmeyen ({frame_cfg})") if frame_cfg >= 0 else "Belirtilmedi",
        "mot_directions": mot_directions,
        "servo_functions": servo_functions,
        "servo_reversed": servo_reversed,
        "servo_limits": servo_limits,
        "pid_params": pid_params,
        "joystick_params": joystick_params,
        "battery_fs_params": battery_fs_params,
        "param_count": len(params),
        "params": params,
    }


# ---------------------------------------------------------------------------
# 2) Intel .HEX Parser -> Contiguous Binary Image + Base Address
# ---------------------------------------------------------------------------
def parse_intel_hex(hex_path: str) -> Tuple[bytes, int]:
    segments: Dict[int, int] = {}
    upper_addr = 0
    min_addr = None
    max_addr = 0

    with open(hex_path, "r", encoding="ascii", errors="ignore") as f:
        for line_no, raw in enumerate(f, 1):
            line = raw.strip()
            if not line or not line.startswith(":"):
                continue
            try:
                raw_bytes = bytes.fromhex(line[1:])
            except ValueError:
                continue
            if len(raw_bytes) < 5:
                continue
            # Checksum verification: sum of all bytes mod 256 == 0
            if (sum(raw_bytes) & 0xFF) != 0:
                raise ValueError(f"Intel HEX checksum hatası (satır {line_no})")
            byte_count = raw_bytes[0]
            addr16 = (raw_bytes[1] << 8) | raw_bytes[2]
            rec_type = raw_bytes[3]
            payload = raw_bytes[4 : 4 + byte_count]
            if rec_type == 0x00:
                base = upper_addr + addr16
                if min_addr is None or base < min_addr:
                    min_addr = base
                if base + byte_count > max_addr:
                    max_addr = base + byte_count
                for i, b in enumerate(payload):
                    segments[base + i] = b
            elif rec_type == 0x01:
                break
            elif rec_type == 0x02 and len(payload) >= 2:
                upper_addr = ((payload[0] << 8) | payload[1]) << 4
            elif rec_type == 0x04 and len(payload) >= 2:
                upper_addr = ((payload[0] << 8) | payload[1]) << 16

    if min_addr is None or max_addr <= min_addr:
        raise ValueError("Intel HEX dosyasında veri kaydı bulunamadı.")

    span = max_addr - min_addr
    if span > 16 * 1024 * 1024:
        raise ValueError(f"HEX adres aralığı aşırı büyük ({span} bayt).")

    buf = bytearray(b"\xFF" * span)
    for addr, b in segments.items():
        buf[addr - min_addr] = b
    return bytes(buf), min_addr


# ---------------------------------------------------------------------------
# 3) ArduPilot .APJ Parser (JSON + Base64 + zlib)
# ---------------------------------------------------------------------------
def parse_apj(apj_path: str) -> Tuple[bytes, int, Dict[str, Any]]:
    with open(apj_path, "r", encoding="utf-8") as f:
        doc = json.load(f)
    if "image" not in doc:
        raise ValueError(".apj dosyasında 'image' alanı bulunamadı.")
    compressed = base64.b64decode(doc["image"])
    image = zlib.decompress(compressed)
    meta = {
        "board_id": doc.get("board_id", -1),
        "board_revision": doc.get("board_revision", 0),
        "git_identity": str(doc.get("git_identity", "")),
        "summary": str(doc.get("summary", "")),
        "image_size": len(image),
    }
    # STM32 ArduPilot APJ images typically map at 0x08004000 (after 16KB bootloader) or 0x08000000
    base_addr = 0x08004000
    if len(image) >= 8:
        reset_vec = struct.unpack_from("<I", image, 4)[0]
        if 0x08000000 <= reset_vec < 0x08004000:
            base_addr = 0x08000000
        elif 0x08020000 <= reset_vec < 0x08200000 and len(image) > 0x2000:
            # Check H7 128KB bootloader offset (0x08020000)
            if (reset_vec - 0x08020000) < len(image):
                base_addr = 0x08020000
    return image, base_addr, meta


# ---------------------------------------------------------------------------
# 4) DataFlash .BIN Log Parser (Magic 0xA3 0x95 -> FMT / PARM / MSG)
# ---------------------------------------------------------------------------
DATAFLASH_FMT_MAP: Dict[str, Tuple[str, int]] = {
    "a": ("32h", 64),
    "b": ("b", 1),
    "B": ("B", 1),
    "h": ("h", 2),
    "H": ("H", 2),
    "i": ("i", 4),
    "I": ("I", 4),
    "f": ("f", 4),
    "d": ("d", 8),
    "n": ("4s", 4),
    "N": ("16s", 16),
    "Z": ("64s", 64),
    "c": ("h", 2),
    "C": ("H", 2),
    "e": ("i", 4),
    "E": ("I", 4),
    "L": ("i", 4),
    "M": ("B", 1),
    "q": ("q", 8),
    "Q": ("Q", 8),
}


def is_dataflash_bin(raw: bytes) -> bool:
    return len(raw) >= 16 and raw[0] == 0xA3 and raw[1] == 0x95


def parse_dataflash_bin(raw: bytes) -> Dict[str, Any]:
    fmt_defs: Dict[int, Tuple[int, str, str, List[str]]] = {}
    params: Dict[str, float] = {}
    messages: List[str] = []

    n = len(raw)
    pos = 0
    while pos + 3 <= n:
        if raw[pos] != 0xA3 or raw[pos + 1] != 0x95:
            pos += 1
            continue
        msg_type = raw[pos + 2]
        if msg_type == 0x80:  # FMT packet (89 bytes total)
            if pos + 89 > n:
                break
            ftype = raw[pos + 3]
            flen = raw[pos + 4]
            fname = raw[pos + 5 : pos + 9].split(b"\x00", 1)[0].decode("ascii", errors="ignore").strip()
            ffmt = raw[pos + 9 : pos + 25].split(b"\x00", 1)[0].decode("ascii", errors="ignore").strip()
            fcols = raw[pos + 25 : pos + 89].split(b"\x00", 1)[0].decode("ascii", errors="ignore").strip().split(",")
            fmt_defs[ftype] = (flen, fname, ffmt, fcols)
            pos += 89
            continue

        if msg_type not in fmt_defs:
            pos += 1
            continue

        flen, fname, ffmt, fcols = fmt_defs[msg_type]
        if flen < 3 or pos + flen > n:
            break

        if fname in ("PARM", "MSG"):
            payload = raw[pos + 3 : pos + flen]
            # Unpack fields sequentially according to ffmt
            off = 0
            vals: Dict[str, Any] = {}
            for ci, fc in enumerate(ffmt):
                spec = DATAFLASH_FMT_MAP.get(fc)
                if not spec or off + spec[1] > len(payload):
                    break
                st_fmt, sz = spec
                val = struct.unpack_from("<" + st_fmt, payload, off)[0]
                if isinstance(val, bytes):
                    val = val.split(b"\x00", 1)[0].decode("ascii", errors="ignore").strip()
                col_name = fcols[ci].strip() if ci < len(fcols) else f"f{ci}"
                vals[col_name] = val
                off += sz
            if fname == "PARM" and "Name" in vals and "Value" in vals:
                p_nm = str(vals["Name"]).upper()
                if p_nm:
                    params[p_nm] = float(vals["Value"])
            elif fname == "MSG" and "Message" in vals:
                msg_s = str(vals["Message"]).strip()
                if msg_s:
                    messages.append(msg_s)

        pos += flen

    fw_ver = ""
    board = ""
    git_hash = ""
    for m in messages:
        mv = re.search(r"(ArduSub|ArduCopter|ArduPlane|ArduRover)\s+V[\d\.]+[\w\-]*", m, re.IGNORECASE)
        if mv and not fw_ver:
            fw_ver = mv.group(0)
        mg = re.search(r"\(([0-9a-f]{7,10})\)", m, re.IGNORECASE)
        if mg and not git_hash:
            git_hash = mg.group(1)
        mb = re.search(r"(Pixhawk\w*|fmuv\d|Cube\w+|Navigator|SpeedyBee\w*|Matek\w*)", m, re.IGNORECASE)
        if mb and not board:
            board = mb.group(1)

    return {
        "params": params,
        "messages": messages[:40],
        "firmware_version": fw_ver,
        "board_name": board,
        "git_hash": git_hash,
    }


# ---------------------------------------------------------------------------
# 5) ARM Cortex-M Vector Table, .rodata Identity & Thumb-2/VFPv4 Matrix Scanner
# ---------------------------------------------------------------------------
def validate_cortex_m_header(image: bytes) -> Dict[str, Any]:
    if len(image) < 8:
        return {"valid": False, "sp": 0, "reset_handler": 0}
    sp, reset = struct.unpack_from("<II", image, 0)
    sp_ok = (0x20000000 <= sp <= 0x24200000) or (0x10000000 <= sp <= 0x10040000) or (0x30000000 <= sp <= 0x38010000)
    reset_ok = (0x08000001 <= reset <= 0x08400000) and ((reset & 1) == 1)
    return {"valid": bool(sp_ok and reset_ok), "sp": sp, "reset_handler": reset}


def scan_rodata_identity(image: bytes) -> Dict[str, Any]:
    # Extract printable ASCII strings >= 5 chars
    strings = re.findall(rb"[ -~]{5,120}", image)
    fw_version = ""
    autopilot_kind = "UNKNOWN"
    git_hash = ""
    board_name = ""

    for raw_s in strings:
        s = raw_s.decode("ascii", errors="ignore")
        m_sub = re.search(r"ArduSub\s+V[\d\.]+[\w\-\.]*", s)
        if m_sub:
            fw_version = m_sub.group(0)
            autopilot_kind = "ArduSub"
            mg = re.search(r"\(([0-9a-f]{7,10})\)", s)
            if mg:
                git_hash = mg.group(1)
        elif autopilot_kind == "UNKNOWN":
            for other in ("ArduCopter", "ArduPlane", "ArduRover", "AntennaTracker"):
                m_o = re.search(rf"{other}\s+V[\d\.]+[\w\-\.]*", s)
                if m_o:
                    fw_version = m_o.group(0)
                    autopilot_kind = other
                    mg = re.search(r"\(([0-9a-f]{7,10})\)", s)
                    if mg:
                        git_hash = mg.group(1)
        if not board_name:
            mb = re.search(
                r"\b(Pixhawk6X|Pixhawk6C|Pixhawk4|Pixhawk1|CubeOrangePlus|CubeOrange|CubeBlack|CubeYellow|fmuv5|fmuv3|fmuv2|Navigator|SpeedyBeeF4|MatekH743|KakuteH7)\b",
                s,
                re.IGNORECASE,
            )
            if mb:
                board_name = mb.group(1)

    return {
        "autopilot_kind": autopilot_kind,
        "is_wrong_autopilot": autopilot_kind not in ("ArduSub", "UNKNOWN"),
        "firmware_version": fw_version,
        "git_hash": git_hash,
        "board_name": board_name,
    }


def _decode_vfp_imm8(imm8: int) -> float:
    """Exact ARM VFPv4 VMOV.F32 modified immediate float32 decoder (a b c d e f g h)."""
    sign = -1.0 if (imm8 & 0x80) else 1.0
    b = (imm8 >> 6) & 1
    cd = (imm8 >> 4) & 0x3
    efgh = imm8 & 0xF
    exp_bits = (((1 - b) << 2) | cd) - 3
    mant = 1.0 + (float(efgh) / 16.0)
    return sign * mant * (2.0 ** exp_bits)


def _decode_thumb_mod_imm(i_bit: int, imm3: int, imm8: int) -> int:
    """Decode ARM Thumb-2 12-bit modified immediate constant."""
    imm12 = (i_bit << 11) | (imm3 << 8) | imm8
    top4 = (imm12 >> 8) & 0xF
    if top4 == 0:
        return imm8
    if top4 == 1:
        return (imm8 << 16) | imm8
    if top4 == 2:
        return (imm8 << 24) | (imm8 << 8)
    if top4 == 3:
        return (imm8 << 24) | (imm8 << 16) | (imm8 << 8) | imm8
    val = 0x80 | (imm8 & 0x7F)
    rot = (imm12 >> 7) & 0x1F
    return ((val >> rot) | ((val << (32 - rot)) & 0xFFFFFFFF)) & 0xFFFFFFFF


def _decode_bl_target(hw1: int, hw2: int, pc: int) -> Optional[int]:
    """Decode 32-bit Thumb-2 BL target address from halfwords hw1, hw2 at byte offset pc."""
    if (hw1 & 0xF800) != 0xF000 or (hw2 & 0xD000) != 0xD000:
        return None
    s = (hw1 >> 10) & 1
    imm10 = hw1 & 0x03FF
    j1 = (hw2 >> 13) & 1
    j2 = (hw2 >> 11) & 1
    imm11 = hw2 & 0x07FF
    i1 = 1 - (j1 ^ s)
    i2 = 1 - (j2 ^ s)
    imm25 = (s << 24) | (i1 << 23) | (i2 << 22) | (imm10 << 12) | (imm11 << 1)
    if s:
        imm25 -= 1 << 25
    return (pc + 4) + imm25


def _is_thumb32(hw1: int) -> bool:
    top5 = hw1 >> 11
    return top5 in (0x1D, 0x1E, 0x1F)


def _simulate_block_for_add_motor(image: bytes, start_off: int, end_off: int) -> Tuple[Dict[int, int], Dict[int, float]]:
    """
    Lightweight forward decoder over Thumb-2 + VFPv4 instructions in [start_off, end_off)
    tracking integer regs r0..r12 and single-precision VFP regs s0..s15.
    """
    iregs: Dict[int, int] = {}
    sregs: Dict[int, float] = {}
    n = len(image)
    pc = start_off

    while pc + 2 <= end_off and pc + 2 <= n:
        hw1 = struct.unpack_from("<H", image, pc)[0]
        if _is_thumb32(hw1) and pc + 4 <= end_off and pc + 4 <= n:
            hw2 = struct.unpack_from("<H", image, pc + 2)[0]
            # 1) VLDR.32 Sd, [PC, #±imm]
            # Encoding: hw1 = 1110 1101 U D 01 1111 ; hw2 = Vd(15:12) 1010 imm8(7:0)
            if (hw1 & 0xFF3F) == 0xED1F and (hw2 & 0x0F00) == 0x0A00:
                u_bit = (hw1 >> 7) & 1
                d_bit = (hw1 >> 6) & 1
                vd = (hw2 >> 12) & 0xF
                sd = (vd << 1) | d_bit
                imm8 = hw2 & 0xFF
                base_pc = (pc + 4) & ~3
                lit_addr = base_pc + (imm8 * 4) if u_bit else base_pc - (imm8 * 4)
                if 0 <= lit_addr <= n - 4:
                    fval = struct.unpack_from("<f", image, lit_addr)[0]
                    if math.isfinite(fval):
                        sregs[sd] = fval
            # 2) VMOV.F32 Sd, #imm8
            # Encoding: hw1 = 1110 1110 1 D 11 imm4H ; hw2 = Vd 1010 0 0 0 0 imm4L
            elif (hw1 & 0xFFB0) == 0xEEB0 and (hw2 & 0x0FF0) == 0x0A00:
                d_bit = (hw1 >> 6) & 1
                vd = (hw2 >> 12) & 0xF
                sd = (vd << 1) | d_bit
                imm8 = ((hw1 & 0xF) << 4) | (hw2 & 0xF)
                sregs[sd] = _decode_vfp_imm8(imm8)
            # 3) VMOV.F32 Sd, Sm (register copy)
            # Encoding: hw1 = 1110 1110 1 D 11 0000 ; hw2 = Vd 1010 0 1 M 0 Vm
            elif (hw1 & 0xFFBF) == 0xEEB0 and (hw2 & 0x0FD0) == 0x0A40:
                d_bit = (hw1 >> 6) & 1
                m_bit = (hw2 >> 5) & 1
                sd = (((hw2 >> 12) & 0xF) << 1) | d_bit
                sm = ((hw2 & 0xF) << 1) | m_bit
                if sm in sregs:
                    sregs[sd] = sregs[sm]
            # 4) VNEG.F32 Sd, Sm
            # Encoding: hw1 = 1110 1110 1 D 11 0001 ; hw2 = Vd 1010 0 1 M 0 Vm
            elif (hw1 & 0xFFBF) == 0xEEB1 and (hw2 & 0x0FD0) == 0x0A40:
                d_bit = (hw1 >> 6) & 1
                m_bit = (hw2 >> 5) & 1
                sd = (((hw2 >> 12) & 0xF) << 1) | d_bit
                sm = ((hw2 & 0xF) << 1) | m_bit
                if sm in sregs:
                    sregs[sd] = -sregs[sm]
            # 5) VSUB.F32 Sd, Sn, Sm (if Sn == Sm -> 0.0!)
            elif (hw1 & 0xFF30) == 0xEE30 and (hw2 & 0x0F50) == 0x0A40:
                d_bit = (hw1 >> 6) & 1
                n_bit = (hw2 >> 7) & 1
                m_bit = (hw2 >> 5) & 1
                sd = (((hw2 >> 12) & 0xF) << 1) | d_bit
                sn = ((hw1 & 0xF) << 1) | n_bit
                sm = ((hw2 & 0xF) << 1) | m_bit
                if sn == sm:
                    sregs[sd] = 0.0
            # 6) VMOV Sn, Rt (ARM core reg -> VFP single reg, e.g. zeroing via r3=0!)
            # Encoding: hw1 = 1110 1110 0000 Vn ; hw2 = Rt 1010 N 001 0000
            elif (hw1 & 0xFFF0) == 0xEE00 and (hw2 & 0x0F7F) == 0x0A10:
                vn = hw1 & 0xF
                n_bit = (hw2 >> 7) & 1
                rt = (hw2 >> 12) & 0xF
                sn = (vn << 1) | n_bit
                if rt in iregs:
                    raw_i = iregs[rt] & 0xFFFFFFFF
                    fval = struct.unpack("<f", struct.pack("<I", raw_i))[0]
                    if math.isfinite(fval):
                        sregs[sn] = fval
            # 7) MOV.W Rd, #mod_imm  (T2: hw1 = 1111 0 i 00 010 S 1111 ; hw2 = 0 imm3 Rd imm8)
            elif (hw1 & 0xFBEF) == 0xF04F and (hw2 & 0x8000) == 0:
                i_bit = (hw1 >> 10) & 1
                imm3 = (hw2 >> 12) & 0x7
                rd = (hw2 >> 8) & 0xF
                imm8 = hw2 & 0xFF
                iregs[rd] = _decode_thumb_mod_imm(i_bit, imm3, imm8)
            # 8) MOVW Rd, #imm16  (T3: hw1 = 1111 0 i 10 0100 imm4 ; hw2 = 0 imm3 Rd imm8)
            elif (hw1 & 0xFBF0) == 0xF240 and (hw2 & 0x8000) == 0:
                i_bit = (hw1 >> 10) & 1
                imm4 = hw1 & 0xF
                imm3 = (hw2 >> 12) & 0x7
                rd = (hw2 >> 8) & 0xF
                imm8 = hw2 & 0xFF
                iregs[rd] = (imm4 << 12) | (i_bit << 11) | (imm3 << 8) | imm8
            # 9) LDR.W Rt, [PC, #±imm12]
            elif (hw1 & 0xFF7F) == 0xF85F:
                u_bit = (hw1 >> 7) & 1
                rt = (hw2 >> 12) & 0xF
                imm12 = hw2 & 0xFFF
                base_pc = (pc + 4) & ~3
                lit_addr = base_pc + imm12 if u_bit else base_pc - imm12
                if 0 <= lit_addr <= n - 4:
                    iregs[rt] = struct.unpack_from("<I", image, lit_addr)[0]
            pc += 4
        else:
            # 16-bit Thumb instructions
            # 1) MOVS Rd, #imm8 (0010 0 Rd imm8)
            if (hw1 & 0xF800) == 0x2000:
                rd = (hw1 >> 8) & 0x7
                iregs[rd] = hw1 & 0xFF
            # 2) MOV Rd, Rm (0100 0110 D Rm Rd)
            elif (hw1 & 0xFF00) == 0x4600:
                d_bit = (hw1 >> 7) & 1
                rm = (hw1 >> 3) & 0xF
                rd = (d_bit << 3) | (hw1 & 0x7)
                if rm in iregs:
                    iregs[rd] = iregs[rm]
            # 3) LDR Rt, [PC, #imm8*4] (0100 1 Rt imm8)
            elif (hw1 & 0xF800) == 0x4800:
                rt = (hw1 >> 8) & 0x7
                imm8 = hw1 & 0xFF
                lit_addr = ((pc + 4) & ~3) + (imm8 * 4)
                if 0 <= lit_addr <= n - 4:
                    iregs[rt] = struct.unpack_from("<I", image, lit_addr)[0]
            pc += 2

    return iregs, sregs


def _match_standard_frame(matrix: List[List[float]]) -> int:
    for fid, ref in ARDUSUB_STANDARD_MATRICES.items():
        if len(ref) != len(matrix):
            continue
        ok = True
        for r_m, r_ref in zip(matrix, ref):
            for a, b in zip(r_m, r_ref):
                if abs(a - b) > 0.08:
                    ok = False
                    break
            if not ok:
                break
        if ok:
            return fid
    return 7  # SUB_FRAME_CUSTOM


def scan_thumb2_setup_motors(image: bytes) -> Dict[str, Any]:
    """
    Scans STM32 Thumb-2 + VFPv4 firmware binary for AP_Motors6DOF::add_motor_raw_6dof
    call clusters and extracts motor mixing matrices (including SUB_FRAME_CUSTOM = 7!).
    """
    n = len(image)
    if n < 32:
        return {"found": False, "confidence": 0.0, "matrices": [], "custom_matrix": []}

    # 1) Collect all 32-bit BL call sites grouped by target address
    calls_by_target: Dict[int, List[int]] = {}
    pc = 0
    while pc + 4 <= n:
        hw1 = struct.unpack_from("<H", image, pc)[0]
        if (hw1 & 0xF800) == 0xF000:
            hw2 = struct.unpack_from("<H", image, pc + 2)[0]
            tgt = _decode_bl_target(hw1, hw2, pc)
            if tgt is not None and 0 <= tgt < n:
                calls_by_target.setdefault(tgt, []).append(pc)
                pc += 4
                continue
        pc += 2

    # 2) Inspect candidate targets invoked >= 3 times with dense clusters (<= 160 B apart)
    best_blocks: List[Dict[str, Any]] = []
    best_target = -1

    for tgt, call_sites in calls_by_target.items():
        if len(call_sites) < 3 or len(call_sites) > 200:
            continue
        call_sites.sort()

        # Partition call sites into dense clusters (<= 160 bytes between consecutive BLs)
        clusters: List[List[int]] = []
        cur_cl: List[int] = [call_sites[0]]
        for cs in call_sites[1:]:
            if cs - cur_cl[-1] <= 160:
                cur_cl.append(cs)
            else:
                if len(cur_cl) >= 3:
                    clusters.append(cur_cl)
                cur_cl = [cs]
        if len(cur_cl) >= 3:
            clusters.append(cur_cl)

        if not clusters:
            continue

        extracted_blocks_for_tgt: List[Dict[str, Any]] = []
        for cl in clusters:
            # Maintain carry-over registers for common constants hoisted before a block (e.g. s0 = 0.0)
            block_rows: Dict[int, List[float]] = {}
            valid_calls = 0
            prev_end = max(0, cl[0] - 80)
            carry_s: Dict[int, float] = {}

            for call_pc in cl:
                win_start = max(prev_end, call_pc - 76)
                ir, sr = _simulate_block_for_add_motor(image, win_start, call_pc)
                # Merge newly loaded VFP registers over carried constants
                merged_s = dict(carry_s)
                merged_s.update(sr)
                # Preserve zero constants across calls only if register wasn't clobbered
                for k_s, v_s in sr.items():
                    if abs(v_s) < 1e-6:
                        carry_s[k_s] = 0.0

                prev_end = call_pc + 4
                mot_num = ir.get(1, -1)
                if not (0 <= mot_num <= 11):
                    continue
                factors = [merged_s.get(k, 0.0) for k in range(6)]
                # Sanity check: all factors bounded in [-2.5, +2.5], at least 1 non-zero factor
                if not all(math.isfinite(f) and abs(f) <= 2.5 for f in factors):
                    continue
                if max(abs(f) for f in factors) < 0.05:
                    continue
                # Round tiny IEEE noise
                factors = [round(f, 4) for f in factors]
                block_rows[mot_num] = factors
                valid_calls += 1

            # A valid frame block has 3..12 contiguous motors starting at motor_num 0!
            if 3 <= len(block_rows) <= 12 and 0 in block_rows:
                max_m = max(block_rows.keys())
                if max_m + 1 == len(block_rows):
                    mat = [block_rows[m] for m in range(max_m + 1)]
                    fid = _match_standard_frame(mat)
                    extracted_blocks_for_tgt.append({
                        "frame_guess": fid,
                        "frame_name": ARDUSUB_FRAME_NAMES.get(fid, "CUSTOM"),
                        "motor_count": len(mat),
                        "offset_hex": hex(cl[0]),
                        "matrix_nx6": mat,
                    })

        if len(extracted_blocks_for_tgt) > len(best_blocks):
            best_blocks = extracted_blocks_for_tgt
            best_target = tgt

    if not best_blocks:
        return {"found": False, "confidence": 0.0, "matrices": [], "custom_matrix": []}

    custom_blocks = [b for b in best_blocks if b["frame_guess"] == 7]
    chosen_custom = custom_blocks[-1]["matrix_nx6"] if custom_blocks else []
    # High confidence when multiple standard frames or clean custom 4-12 motor block decoded
    conf = min(98.0, 62.0 + 8.0 * len(best_blocks) + (12.0 if chosen_custom else 0.0))
    return {
        "found": True,
        "confidence": round(conf, 1),
        "add_motor_target_hex": hex(best_target),
        "matrices": best_blocks,
        "custom_matrix": chosen_custom,
    }


# ---------------------------------------------------------------------------
# 6) Optional .CPP & .LUA Motor Matrix Parsers
# ---------------------------------------------------------------------------
def parse_cpp_or_lua_matrix(text: str) -> List[List[float]]:
    rows: Dict[int, List[float]] = {}
    # Match add_motor_raw_6dof(AP_MOTORS_MOT_1, r, p, y, t, f, l, ...) or Motors_6DoF:add_motor(0, r, p, y, t, f, l, ...)
    pat = re.compile(
        r"(?:add_motor_raw_6dof|add_motor)\s*\(\s*"
        r"(?:AP_MOTORS_MOT_)?(\d+)\s*,\s*"
        r"([-+]?(?:\d+\.\d*|\.\d+|\d+))f?\s*,\s*"
        r"([-+]?(?:\d+\.\d*|\.\d+|\d+))f?\s*,\s*"
        r"([-+]?(?:\d+\.\d*|\.\d+|\d+))f?\s*,\s*"
        r"([-+]?(?:\d+\.\d*|\.\d+|\d+))f?\s*,\s*"
        r"([-+]?(?:\d+\.\d*|\.\d+|\d+))f?\s*,\s*"
        r"([-+]?(?:\d+\.\d*|\.\d+|\d+))f?",
        re.IGNORECASE,
    )
    uses_one_based = "AP_MOTORS_MOT_" in text
    for m in pat.finditer(text):
        idx = int(m.group(1))
        if uses_one_based and idx >= 1:
            idx -= 1
        if 0 <= idx <= 11:
            rows[idx] = [round(float(m.group(k)), 4) for k in range(2, 8)]
    if not rows:
        return []
    max_i = max(rows.keys())
    return [rows.get(i, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]) for i in range(max_i + 1)]


# ---------------------------------------------------------------------------
# Unified Analysis Entry Point
# ---------------------------------------------------------------------------
def analyze_file(input_path: str, extra_param_path: str = "") -> Dict[str, Any]:
    if not os.path.isfile(input_path):
        return {"ok": False, "error": f"Dosya bulunamadı: {input_path}"}

    ext = os.path.splitext(input_path)[1].lower()
    result: Dict[str, Any] = {
        "ok": True,
        "source_file": input_path,
        "source_ext": ext,
        "file_kind": "unknown",
        "autopilot_kind": "ArduSub",
        "is_wrong_autopilot": False,
        "firmware_version": "",
        "git_hash": "",
        "board_name": "",
        "cortex_m_valid": False,
        "frame_config": -1,
        "frame_name": "Belirtilmedi",
        "motor_matrix_nx6": [],
        "matrix_source": "",
        "extraction_confidence": 0.0,
        "extracted_frame_blocks": [],
        "mot_directions": {},
        "servo_functions": {},
        "servo_reversed": {},
        "servo_limits": {},
        "pid_params": {},
        "joystick_params": {},
        "battery_fs_params": {},
        "params": {},
        "warnings": [],
    }

    params: Dict[str, float] = {}

    if ext in (".param", ".parm", ".txt"):
        result["file_kind"] = "param"
        with open(input_path, "r", encoding="utf-8", errors="ignore") as f:
            params = parse_param_text(f.read())
        if not params:
            return {"ok": False, "error": "Parametre dosyasında geçerli ArduSub parametresi bulunamadı."}
        result["extraction_confidence"] = 100.0

    elif ext in (".cpp", ".h", ".lua"):
        result["file_kind"] = "source_code"
        with open(input_path, "r", encoding="utf-8", errors="ignore") as f:
            txt = f.read()
        mat = parse_cpp_or_lua_matrix(txt)
        if not mat:
            return {"ok": False, "error": "Kaynak kodda add_motor_raw_6dof / add_motor matrisi bulunamadı."}
        result["motor_matrix_nx6"] = mat
        result["frame_config"] = _match_standard_frame(mat)
        result["frame_name"] = ARDUSUB_FRAME_NAMES.get(result["frame_config"], "CUSTOM")
        result["matrix_source"] = f"source_code ({ext})"
        result["extraction_confidence"] = 100.0

    elif ext in (".hex", ".apj", ".bin"):
        raw_image: bytes = b""
        if ext == ".hex":
            result["file_kind"] = "firmware_hex"
            raw_image, _ = parse_intel_hex(input_path)
        elif ext == ".apj":
            result["file_kind"] = "firmware_apj"
            raw_image, _, apj_meta = parse_apj(input_path)
            if apj_meta.get("git_identity"):
                result["git_hash"] = apj_meta["git_identity"]
            if apj_meta.get("summary"):
                result["board_name"] = apj_meta["summary"]
        else:
            with open(input_path, "rb") as f:
                raw_image = f.read()
            if is_dataflash_bin(raw_image):
                result["file_kind"] = "dataflash_log"
                df = parse_dataflash_bin(raw_image)
                params = df["params"]
                result["firmware_version"] = df["firmware_version"]
                result["board_name"] = df["board_name"]
                result["git_hash"] = df["git_hash"]
                result["extraction_confidence"] = 100.0 if params else 0.0
                if not params:
                    result["warnings"].append("DataFlash .BIN kaydında PARM mesajı bulunamadı.")
                raw_image = b""
            else:
                result["file_kind"] = "firmware_bin"

        if raw_image:
            hdr = validate_cortex_m_header(raw_image)
            result["cortex_m_valid"] = hdr["valid"]
            if not hdr["valid"]:
                result["warnings"].append(
                    "Uyarı: ARM Cortex-M vektör tablosu standart STM32 SRAM/Flash aralığında değil (bootloader offset veya ham kesit olabilir)."
                )
            ident = scan_rodata_identity(raw_image)
            result["autopilot_kind"] = ident["autopilot_kind"]
            result["is_wrong_autopilot"] = ident["is_wrong_autopilot"]
            if ident["firmware_version"]:
                result["firmware_version"] = ident["firmware_version"]
            if ident["git_hash"] and not result["git_hash"]:
                result["git_hash"] = ident["git_hash"]
            if ident["board_name"] and not result["board_name"]:
                result["board_name"] = ident["board_name"]

            if ident["is_wrong_autopilot"]:
                result["warnings"].append(
                    f"KRİTİK: Bu firmware ArduSub değil ({ident['autopilot_kind']})! Sualtı ROV için ArduSub yazılımı yükleyin."
                )

            scan = scan_thumb2_setup_motors(raw_image)
            if scan["found"]:
                result["extraction_confidence"] = scan["confidence"]
                result["extracted_frame_blocks"] = scan["matrices"]
                if scan["custom_matrix"]:
                    result["motor_matrix_nx6"] = scan["custom_matrix"]
                    result["frame_config"] = 7
                    result["frame_name"] = ARDUSUB_FRAME_NAMES[7]
                    result["matrix_source"] = "thumb2_binary_custom"
                else:
                    # Pick the 8-motor heavy or largest extracted standard frame as default until .param specifies FRAME_CONFIG
                    best_b = max(scan["matrices"], key=lambda b: b["motor_count"])
                    result["motor_matrix_nx6"] = best_b["matrix_nx6"]
                    result["frame_config"] = best_b["frame_guess"]
                    result["frame_name"] = best_b["frame_name"]
                    result["matrix_source"] = "thumb2_binary_standard"
            else:
                result["warnings"].append(
                    "Firmware ikilisinden setup_motors() makine kodu otomatik çözülemedi; FRAME_CONFIG veya .param dosyasıyla matris seçebilirsiniz."
                )
    else:
        return {
            "ok": False,
            "error": f"Desteklenmeyen dosya türü ({ext}). .param, .parm, .hex, .apj, .bin, .BIN, .cpp veya .lua kullanın.",
        }

    # Merge optional companion .param file (e.g. .apj/.hex + user's .param together!)
    if extra_param_path and os.path.isfile(extra_param_path):
        with open(extra_param_path, "r", encoding="utf-8", errors="ignore") as f:
            extra_p = parse_param_text(f.read())
        params.update(extra_p)

    # Apply parameter summary & resolve frame matrix from FRAME_CONFIG when available
    if params:
        ps = summarize_params(params)
        result["mot_directions"] = ps["mot_directions"]
        result["servo_functions"] = ps["servo_functions"]
        result["servo_reversed"] = ps["servo_reversed"]
        result["servo_limits"] = ps["servo_limits"]
        result["pid_params"] = ps["pid_params"]
        result["joystick_params"] = ps["joystick_params"]
        result["battery_fs_params"] = ps["battery_fs_params"]
        result["params"] = ps["params"]

        fc = ps["frame_config"]
        if fc >= 0:
            result["frame_config"] = fc
            result["frame_name"] = ps["frame_name"]
            if fc == 7:
                # Prefer extracted binary custom matrix if present
                if not result["motor_matrix_nx6"]:
                    result["warnings"].append(
                        "FRAME_CONFIG = 7 (CUSTOM) seçili ancak özel motor matrisi yalnız .param dosyasından okunamaz; lütfen .apj/.hex/.bin firmware veya .cpp/.lua ekleyin ya da tabloyu manuel düzenleyin."
                    )
            elif fc in ARDUSUB_STANDARD_MATRICES:
                # If firmware had an extracted block matching this frame, use it; otherwise official standard matrix!
                matched_bin = [b for b in result["extracted_frame_blocks"] if b["frame_guess"] == fc]
                if matched_bin:
                    result["motor_matrix_nx6"] = matched_bin[0]["matrix_nx6"]
                    result["matrix_source"] = "thumb2_binary_matched_param"
                else:
                    result["motor_matrix_nx6"] = ARDUSUB_STANDARD_MATRICES[fc]
                    result["matrix_source"] = "ardusub_standard_frame_config"

    return result


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: python ardusub_firmware_analyzer.py <input_file> [--param <extra.param>] [--out <out.json>]", file=sys.stderr)
        return 2

    input_path = sys.argv[1]
    extra_param = ""
    out_json = ""
    i = 2
    while i < len(sys.argv):
        if sys.argv[i] == "--param" and i + 1 < len(sys.argv):
            extra_param = sys.argv[i + 1]
            i += 2
        elif sys.argv[i] == "--out" and i + 1 < len(sys.argv):
            out_json = sys.argv[i + 1]
            i += 2
        else:
            i += 1

    try:
        res = analyze_file(input_path, extra_param)
    except Exception as exc:
        res = {"ok": False, "error": str(exc)}

    payload = json.dumps(res, ensure_ascii=False, indent=2)
    if out_json:
        os.makedirs(os.path.dirname(os.path.abspath(out_json)), exist_ok=True)
        with open(out_json, "w", encoding="utf-8") as f:
            f.write(payload)
    print(payload)
    return 0 if res.get("ok", False) else 1


if __name__ == "__main__":
    sys.exit(main())
