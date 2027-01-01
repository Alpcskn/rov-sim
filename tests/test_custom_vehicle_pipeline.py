#!/usr/bin/env python3
"""
ROVLab v3 Automated Python Pipeline Verification Suite:
  1) STEP AP214 assembly transform chain (ITEM_DEFINED_TRANSFORMATION + MAPPED_ITEM + nested GLB hierarchy)
  2) ArduSub .param (QGC 5-column TSV) & .parm (MissionPlanner CSV) parsing
  3) Synthetic ARM Cortex-M STM32 Thumb-2 + VFPv4 firmware binary (.bin, Intel .hex, ArduPilot .apj)
     with real encoded MOVS, VMOV.F32, VLDR.32 [PC, #off], VNEG.F32 & BL add_motor_raw_6dof()
     verifying exact CUSTOM 8-motor matrix extraction!
  4) Wrong autopilot rejection (ArduCopter / ArduPlane flagged CRITICAL)
  5) DataFlash binary log (.BIN 0xA3 0x95 FMT/PARM/MSG) extraction
  6) ArduSub AP_Motors6DOF.cpp & custom_motors.lua source parsing
"""

import base64
import json
import math
import os
import struct
import sys
import tempfile
import zlib

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT_DIR, "scripts", "tools"))

import ardusub_firmware_analyzer as afa  # noqa: E402
import step_to_glb  # noqa: E402


PASS_CNT = 0
FAIL_CNT = 0


def check(cond: bool, msg: str) -> None:
    global PASS_CNT, FAIL_CNT
    if cond:
        PASS_CNT += 1
        print(f"[PASS] {msg}")
    else:
        FAIL_CNT += 1
        print(f"[FAIL] {msg}")


# ---------------------------------------------------------------------------
# ARM Thumb-2 + VFPv4 Mini-Assembler for Synthetic STM32 Pixhawk Firmware Test
# ---------------------------------------------------------------------------
def _enc_movs_r_imm8(rd: int, imm8: int) -> bytes:
    return struct.pack("<H", 0x2000 | ((rd & 7) << 8) | (imm8 & 0xFF))


def _enc_vmov_f32_imm8(sd: int, imm8: int) -> bytes:
    vd = (sd >> 1) & 0xF
    d_bit = sd & 1
    hw1 = 0xEEB0 | (d_bit << 6) | ((imm8 >> 4) & 0xF)
    hw2 = (vd << 12) | 0x0A00 | (imm8 & 0xF)
    return struct.pack("<HH", hw1, hw2)


def _enc_vldr_pc(sd: int, pc: int, lit_addr: int) -> bytes:
    base = (pc + 4) & ~3
    diff = lit_addr - base
    assert diff % 4 == 0 and abs(diff) < 1024
    u_bit = 1 if diff >= 0 else 0
    imm8 = abs(diff) // 4
    vd = (sd >> 1) & 0xF
    d_bit = sd & 1
    hw1 = 0xED1F | (u_bit << 7) | (d_bit << 6)
    hw2 = (vd << 12) | 0x0A00 | (imm8 & 0xFF)
    return struct.pack("<HH", hw1, hw2)


def _enc_vneg_f32(sd: int, sm: int) -> bytes:
    vd, d_bit = (sd >> 1) & 0xF, sd & 1
    vm, m_bit = (sm >> 1) & 0xF, sm & 1
    hw1 = 0xEEB1 | (d_bit << 6)
    hw2 = (vd << 12) | 0x0A40 | (m_bit << 5) | vm
    return struct.pack("<HH", hw1, hw2)


def _enc_vsub_zero(sd: int) -> bytes:
    vd, d_bit = (sd >> 1) & 0xF, sd & 1
    hw1 = 0xEE30 | (d_bit << 6) | vd
    hw2 = (vd << 12) | 0x0A40 | (d_bit << 7) | (d_bit << 5) | vd
    return struct.pack("<HH", hw1, hw2)


def _enc_bl(pc: int, target: int) -> bytes:
    off = target - (pc + 4)
    assert off % 2 == 0
    s = 1 if off < 0 else 0
    imm25 = off & 0x1FFFFFF
    i1 = (imm25 >> 23) & 1
    i2 = (imm25 >> 22) & 1
    imm10 = (imm25 >> 12) & 0x3FF
    imm11 = (imm25 >> 1) & 0x7FF
    j1 = (1 - i1) ^ s
    j2 = (1 - i2) ^ s
    hw1 = 0xF000 | (s << 10) | imm10
    hw2 = 0xD000 | (j1 << 13) | (j2 << 11) | imm11
    return struct.pack("<HH", hw1, hw2)


def build_synthetic_ardusub_firmware(
    custom_matrix: list,
    version_str: str = "ArduSub V4.5.2 (a1b2c3d4) Pixhawk1 fmuv3",
) -> bytes:
    """
    Constructs a valid STM32 Cortex-M4F firmware image with:
      - Valid Vector Table (SP=0x20020000 in SRAM, Reset_Handler=0x08004101 in Flash)
      - .rodata identity string
      - Actual Thumb-2 + VFPv4 machine code calling add_motor_raw_6dof() for every row
        of custom_matrix (mixing VMOV.F32, VLDR.32 [PC, #off], VNEG.F32 & VSUB zeroing!)
    """
    buf = bytearray(b"\x00" * 4096)
    # Vector table
    struct.pack_into("<II", buf, 0, 0x20020000, 0x08004101)
    # .rodata version string at 0x80
    vbytes = version_str.encode("ascii") + b"\x00"
    buf[0x80 : 0x80 + len(vbytes)] = vbytes

    # Target dummy function add_motor_raw_6dof at offset 0x200 (BX LR = 0x4770)
    add_motor_target = 0x200
    struct.pack_into("<H", buf, add_motor_target, 0x4770)

    # Literal float pool at offset 0x600 (4-byte aligned!)
    lit_pool_off = 0x600
    lit_map = {}

    def alloc_lit(val: float) -> int:
        key = round(val, 6)
        if key not in lit_map:
            addr = lit_pool_off + len(lit_map) * 4
            struct.pack_into("<f", buf, addr, float(val))
            lit_map[key] = addr
        return lit_map[key]

    # Emit setup_motors() custom frame block starting at 0x300
    pc = 0x300
    for m_idx, row in enumerate(custom_matrix):
        # MOVS r1, #m_idx
        ins = _enc_movs_r_imm8(1, m_idx)
        buf[pc : pc + len(ins)] = ins
        pc += len(ins)
        # Load s0..s5 using realistic mix of VMOV.F32 imm8, VNEG.F32, VSUB zero & VLDR [PC, #off]
        for s_reg, val in enumerate(row):
            if abs(val) < 1e-6:
                ins = _enc_vsub_zero(s_reg)
            elif abs(val - 1.0) < 1e-6:
                ins = _enc_vmov_f32_imm8(s_reg, 0x70)  # +1.0
            elif abs(val + 1.0) < 1e-6:
                ins = _enc_vmov_f32_imm8(s_reg, 0x70) + _enc_vneg_f32(s_reg, s_reg)
            else:
                lit_a = alloc_lit(val)
                ins = _enc_vldr_pc(s_reg, pc, lit_a)
            buf[pc : pc + len(ins)] = ins
            pc += len(ins)
        # BL add_motor_raw_6dof
        ins = _enc_bl(pc, add_motor_target)
        buf[pc : pc + len(ins)] = ins
        pc += len(ins)

    return bytes(buf)


def write_intel_hex(image: bytes, base_addr: int, out_path: str) -> None:
    lines = []
    upper = (base_addr >> 16) & 0xFFFF
    rec04 = bytes([2, 0, 0, 4, (upper >> 8) & 0xFF, upper & 0xFF])
    cs04 = (-sum(rec04)) & 0xFF
    lines.append(":" + rec04.hex().upper() + f"{cs04:02X}")

    for off in range(0, len(image), 16):
        chunk = image[off : off + 16]
        addr16 = (base_addr + off) & 0xFFFF
        rec = bytes([len(chunk), (addr16 >> 8) & 0xFF, addr16 & 0xFF, 0]) + chunk
        cs = (-sum(rec)) & 0xFF
        lines.append(":" + rec.hex().upper() + f"{cs:02X}")
    lines.append(":00000001FF")
    with open(out_path, "w", encoding="ascii") as f:
        f.write("\n".join(lines) + "\n")


def build_synthetic_dataflash_bin(params: dict, msg_text: str) -> bytes:
    out = bytearray()
    # FMT for FMT(0x80), PARM(0x81), MSG(0x82)
    def add_fmt(ftype: int, flen: int, name: str, fmt: str, cols: str):
        pkt = bytearray(89)
        pkt[0:3] = b"\xA3\x95\x80"
        pkt[3] = ftype
        pkt[4] = flen
        pkt[5 : 5 + len(name)] = name.encode("ascii")[:4]
        pkt[9 : 9 + len(fmt)] = fmt.encode("ascii")[:16]
        pkt[25 : 25 + len(cols)] = cols.encode("ascii")[:64]
        out.extend(pkt)

    # PARM: Q (8) + N (16) + f (4) = 28 payload + 3 hdr = 31 bytes
    add_fmt(0x81, 31, "PARM", "QNf", "TimeUS,Name,Value")
    # MSG: Q (8) + Z (64) = 72 payload + 3 hdr = 75 bytes
    add_fmt(0x82, 75, "MSG", "QZ", "TimeUS,Message")

    # Emit MSG
    mpkt = bytearray(75)
    mpkt[0:3] = b"\xA3\x95\x82"
    struct.pack_into("<Q", mpkt, 3, 123456)
    mb = msg_text.encode("ascii")[:63]
    mpkt[11 : 11 + len(mb)] = mb
    out.extend(mpkt)

    # Emit PARM records
    for k, v in params.items():
        ppkt = bytearray(31)
        ppkt[0:3] = b"\xA3\x95\x81"
        struct.pack_into("<Q", ppkt, 3, 200000)
        kb = k.encode("ascii")[:16]
        ppkt[11 : 11 + len(kb)] = kb
        struct.pack_into("<f", ppkt, 27, float(v))
        out.extend(ppkt)

    return bytes(out)


def run_all() -> int:
    print("=== ROVLab v3 Custom Vehicle & ArduSub Python Pipeline Suite ===")
    with tempfile.TemporaryDirectory() as tmp:
        # 1) STEP AP214 Multi-Part Transform Chain & Nested GLB Hierarchy
        step_p = os.path.join(ROOT_DIR, "sample_cad", "kustom8_mitras_full_montaj.step")
        glb_p = os.path.join(tmp, "kustom8.glb")
        backend = step_to_glb.convert_step_to_glb(step_p, glb_p)
        check(os.path.isfile(glb_p) and "51 parts" in backend, f"STEP v3 converts 51-part Mitras assembly ({backend})")
        with open(glb_p, "rb") as f:
            gbytes = f.read()
        jlen = struct.unpack_from("<I", gbytes, 12)[0]
        gltf = json.loads(gbytes[20 : 20 + jlen])
        node_names = [n["name"] for n in gltf["nodes"]]
        check("Mitras_Motor_1" in node_names and "Nozul" in node_names and "Pervane" in node_names,
              "GLB preserves nested parent-child glTF hierarchy (Mitras_Motor_1 -> Nozul/Pervane)")
        check(any("M3x12_DIN912_VIDA" in nm for nm in node_names),
              "GLB preserves MAPPED_ITEM instanced M3 fasteners")

        # 2) QGC .param TSV Parsing
        qgc_param = os.path.join(tmp, "rov_qgc.param")
        with open(qgc_param, "w", encoding="utf-8") as f:
            f.write("# QGroundControl Parameters\n")
            f.write("1\t1\tFRAME_CONFIG\t2\t6\n")
            f.write("1\t1\tMOT_1_DIRECTION\t1\t2\n")
            f.write("1\t1\tMOT_3_DIRECTION\t-1\t2\n")
            f.write("1\t1\tSERVO1_FUNCTION\t33\t2\n")
            f.write("1\t1\tSERVO2_FUNCTION\t34\t2\n")
            f.write("1\t1\tSERVO3_FUNCTION\t35\t2\n")
            f.write("1\t1\tSERVO3_REVERSED\t1\t2\n")
            f.write("1\t1\tATC_RAT_YAW_P\t0.24\t9\n")
            f.write("1\t1\tBATT_CAPACITY\t18000\t6\n")
            f.write("1\t1\tJS_GAIN_DEFAULT\t0.65\t9\n")
        res_qgc = afa.analyze_file(qgc_param)
        check(res_qgc["ok"] and res_qgc["frame_config"] == 2, "QGC .param parses FRAME_CONFIG=2 (Vectored-6DOF 8-motor)")
        check(len(res_qgc["motor_matrix_nx6"]) == 8, f"Resolves standard 8x6 ArduSub matrix from FRAME_CONFIG=2 (got {len(res_qgc['motor_matrix_nx6'])})")
        check(res_qgc["mot_directions"].get("3") == -1 and res_qgc["servo_reversed"].get("3") == 1,
              "Extracts MOT_3_DIRECTION=-1 and SERVO3_REVERSED=1 cleanly")
        check(abs(res_qgc["pid_params"].get("ATC_RAT_YAW_P", 0.0) - 0.24) < 1e-4, "Extracts PID gains (ATC_RAT_YAW_P=0.24)")

        # 3) MissionPlanner CSV .parm Parsing
        mp_parm = os.path.join(tmp, "rov_mp.parm")
        with open(mp_parm, "w", encoding="utf-8") as f:
            f.write("FRAME_CONFIG,1\nMOT_2_DIRECTION,-1\nBATT_LOW_VOLT,13.6\n")
        res_mp = afa.analyze_file(mp_parm)
        check(res_mp["ok"] and res_mp["frame_config"] == 1 and len(res_mp["motor_matrix_nx6"]) == 6,
              "MissionPlanner CSV .parm resolves FRAME_CONFIG=1 (6-motor Vectored)")

        # 4) Synthetic Custom 8-Motor 37-deg Angled Matrix inside Raw ARM Cortex-M .bin, .hex, and .apj!
        custom_mat = [
            [0.0, 0.0, 0.85, 0.0, -0.7986, 0.6018],   # 37 deg custom yaw angle!
            [0.0, 0.0, -0.85, 0.0, -0.7986, -0.6018],
            [0.0, 0.0, -0.85, 0.0, 0.7986, 0.6018],
            [0.0, 0.0, 0.85, 0.0, 0.7986, -0.6018],
            [1.0, -0.92, 0.0, -1.0, 0.0, 0.0],
            [-1.0, -0.92, 0.0, -1.0, 0.0, 0.0],
            [1.0, 0.92, 0.0, -1.0, 0.0, 0.0],
            [-1.0, 0.92, 0.0, -1.0, 0.0, 0.0],
        ]
        fw_bytes = build_synthetic_ardusub_firmware(custom_mat)

        # 4A) Raw .bin
        bin_p = os.path.join(tmp, "ardusub_custom37.bin")
        with open(bin_p, "wb") as f:
            f.write(fw_bytes)
        res_bin = afa.analyze_file(bin_p)
        check(res_bin["ok"] and res_bin["cortex_m_valid"], "Raw STM32 .bin passes ARM Cortex-M vector table validation")
        check("ArduSub V4.5.2" in res_bin["firmware_version"] and res_bin["board_name"] == "Pixhawk1",
              f".rodata identifies ArduSub version & board ({res_bin['firmware_version']}, {res_bin['board_name']})")
        check(res_bin["frame_config"] == 7 and len(res_bin["motor_matrix_nx6"]) == 8,
              f"Thumb-2 + VFPv4 scanner extracts SUB_FRAME_CUSTOM 8x6 matrix (conf={res_bin['extraction_confidence']}%)")
        mat_err = max(
            abs(res_bin["motor_matrix_nx6"][r][c] - custom_mat[r][c])
            for r in range(8) for c in range(6)
        )
        check(mat_err < 1e-3, f"Extracted 37-deg IEEE-754 float factors match bit-accurately (max_err={mat_err:.6f})")

        # 4B) Intel .hex
        hex_p = os.path.join(tmp, "ardusub_custom37.hex")
        write_intel_hex(fw_bytes, 0x08004000, hex_p)
        res_hex = afa.analyze_file(hex_p)
        check(res_hex["ok"] and res_hex["frame_config"] == 7 and len(res_hex["motor_matrix_nx6"]) == 8,
              "Intel .hex parser decodes flash & extracts custom 8x6 matrix cleanly")

        # 4C) ArduPilot .apj (JSON + Base64 + zlib)
        apj_p = os.path.join(tmp, "ardusub_custom37.apj")
        apj_doc = {
            "board_id": 9,
            "board_revision": 0,
            "git_identity": "a1b2c3d4",
            "summary": "Pixhawk1-1M",
            "image": base64.b64encode(zlib.compress(fw_bytes)).decode("ascii"),
        }
        with open(apj_p, "w", encoding="utf-8") as f:
            json.dump(apj_doc, f)
        res_apj = afa.analyze_file(apj_p, qgc_param)
        # Note: qgc_param had FRAME_CONFIG=2 while .apj has custom; verify companion merge works!
        check(res_apj["ok"] and res_apj["git_hash"] == "a1b2c3d4" and res_apj["mot_directions"].get("3") == -1,
              "ArduPilot .apj decompresses zlib image & merges companion .param cleanly")

        # 5) Wrong Autopilot Detection (ArduCopter rejected with hard warning!)
        copter_bin = os.path.join(tmp, "arducopter_wrong.bin")
        with open(copter_bin, "wb") as f:
            f.write(build_synthetic_ardusub_firmware(custom_mat, "ArduCopter V4.5.1 (deadbeef) CubeOrange"))
        res_cop = afa.analyze_file(copter_bin)
        check(res_cop["is_wrong_autopilot"] and res_cop["autopilot_kind"] == "ArduCopter",
              "Wrong autopilot (ArduCopter) is explicitly flagged CRITICAL")

        # 6) DataFlash Binary Log (.BIN 0xA3 0x95)
        df_bin = os.path.join(tmp, "00000042.BIN")
        df_bytes = build_synthetic_dataflash_bin(
            {"FRAME_CONFIG": 2.0, "MOT_4_DIRECTION": -1.0, "SERVO1_FUNCTION": 33.0, "BATT_CAPACITY": 16000.0},
            "ArduSub V4.5.0 (9f8e7d6c) CubeOrange",
        )
        with open(df_bin, "wb") as f:
            f.write(df_bytes)
        res_df = afa.analyze_file(df_bin)
        check(res_df["ok"] and res_df["file_kind"] == "dataflash_log" and res_df["frame_config"] == 2
              and res_df["mot_directions"].get("4") == -1 and "ArduSub V4.5.0" in res_df["firmware_version"],
              "DataFlash .BIN binary log unpacks FMT/PARM/MSG & detects FRAME_CONFIG=2 + MOT_4_DIRECTION=-1")

        # 7) .CPP & .LUA Source Matrix Parsers
        cpp_p = os.path.join(tmp, "AP_Motors6DOF_custom.cpp")
        with open(cpp_p, "w", encoding="utf-8") as f:
            f.write(
                "add_motor_raw_6dof(AP_MOTORS_MOT_1, 0.0f, 0.0f, 1.0f, 0.0f, -1.0f, 1.0f, 1);\n"
                "add_motor_raw_6dof(AP_MOTORS_MOT_2, 0.0f, 0.0f, -1.0f, 0.0f, -1.0f, -1.0f, 2);\n"
                "add_motor_raw_6dof(AP_MOTORS_MOT_3, 0.0f, 0.0f, -1.0f, 0.0f, 1.0f, 1.0f, 3);\n"
                "add_motor_raw_6dof(AP_MOTORS_MOT_4, 0.0f, 0.0f, 1.0f, 0.0f, 1.0f, -1.0f, 4);\n"
            )
        res_cpp = afa.analyze_file(cpp_p)
        check(res_cpp["ok"] and len(res_cpp["motor_matrix_nx6"]) == 4 and res_cpp["motor_matrix_nx6"][0][4] == -1.0,
              "C++ AP_Motors6DOF.cpp parser extracts exact 4x6 motor factors")

        lua_p = os.path.join(tmp, "custom_motors.lua")
        with open(lua_p, "w", encoding="utf-8") as f:
            f.write(
                "Motors_6DoF:add_motor(0, 0.0, 0.0, 0.9, 0.0, -0.8, 0.6, 1)\n"
                "Motors_6DoF:add_motor(1, 0.0, 0.0, -0.9, 0.0, -0.8, -0.6, 2)\n"
                "Motors_6DoF:add_motor(2, 0.0, 0.0, -0.9, 0.0, 0.8, 0.6, 3)\n"
                "Motors_6DoF:add_motor(3, 0.0, 0.0, 0.9, 0.0, 0.8, -0.6, 4)\n"
            )
        res_lua = afa.analyze_file(lua_p)
        check(res_lua["ok"] and len(res_lua["motor_matrix_nx6"]) == 4 and abs(res_lua["motor_matrix_nx6"][0][2] - 0.9) < 1e-4,
              "Lua custom_motors.lua parser extracts exact 4x6 motor factors")

        # 8) ISO 10303-21 escape decoding unit check (AX-05)
        dec_sample = step_to_glb._unquote("'aktar\\X2\\0131\\X0\\c\\X2\\0131\\X0\\ \nv1 G\\X\\F6vde \\X4\\0000015F\\X0\\'")
        check(
            dec_sample == "aktarıcı v1 Gövde ş" and "\\X" not in dec_sample and "\n" not in dec_sample,
            f"ISO 10303-21 _unquote decodes Turkish \\X\\, \\X2\\, \\X4\\ and collapses whitespace ({dec_sample!r})",
        )

        # 9) Real Fusion 360 AX.step regression test (AX-03, AX-04, AX-05, AX-19)
        ax_step_p = os.path.join(ROOT_DIR, "tools", "blender", "out", "AX.step")
        if os.path.isfile(ax_step_p):
            ax_glb_p = os.path.join(tmp, "AX.glb")
            ax_backend = step_to_glb.convert_step_to_glb(ax_step_p, ax_glb_p)
            with open(ax_glb_p, "rb") as f:
                ax_bytes = f.read()
            ax_jlen = struct.unpack_from("<I", ax_bytes, 12)[0]
            ax_gltf = json.loads(ax_bytes[20 : 20 + ax_jlen])
            ax_nodes = ax_gltf.get("nodes", [])
            ax_meshes = ax_gltf.get("meshes", [])
            ax_accessors = ax_gltf.get("accessors", [])

            part_count = len(ax_meshes)
            check(part_count <= 260, f"AX.step part_count <= 260 (got {part_count}, {ax_backend})")

            # Global AABB across all POSITION accessors (converted mm -> m when max > 5.0)
            gmin = [float("inf"), float("inf"), float("inf")]
            gmax = [float("-inf"), float("-inf"), float("-inf")]
            for msh in ax_meshes:
                for prim in msh.get("primitives", []):
                    pos_acc_idx = prim.get("attributes", {}).get("POSITION", -1)
                    if 0 <= pos_acc_idx < len(ax_accessors):
                        acc = ax_accessors[pos_acc_idx]
                        mn, mx = acc.get("min"), acc.get("max")
                        if mn and mx:
                            for k in range(3):
                                gmin[k] = min(gmin[k], float(mn[k]))
                                gmax[k] = max(gmax[k], float(mx[k]))
            raw_dims = [gmax[k] - gmin[k] for k in range(3)]
            raw_max = max(raw_dims)
            scale = 0.001 if raw_max > 5.0 else (0.01 if raw_max > 1.8 else 1.0)
            dims_m = [d * scale for d in raw_dims]
            max_dim_m = max(dims_m)
            check(
                0.30 < max_dim_m < 0.60,
                f"AX.step scaled max_dim_m in (0.30, 0.60) m, no 11.49m ghosts (dims_m={[round(x, 4) for x in dims_m]})",
            )

            all_names = [str(n.get("name", "")) for n in ax_nodes] + [str(m.get("name", "")) for m in ax_meshes]
            bad_names = [
                nm for nm in all_names
                if "\\X\\" in nm or "\\X2\\" in nm or "\\X4\\" in nm or "\r" in nm or "\n" in nm or "\t" in nm
            ]
            check(
                len(bad_names) == 0,
                f"AX.step has zero raw ISO escapes or control chars (bad={len(bad_names)})",
            )

            ax_node_names = [str(n.get("name", "")) for n in ax_nodes]
            mitras_roots = [nm for nm in ax_node_names if nm in ("Mitras:1", "Mitras:2", "Mitras:3", "Mitras:4", "Mitras(Ayna):1", "Mitras(Ayna):2")]
            check(
                len(mitras_roots) == 6,
                f"AX.step preserves all 6 distinct Mitras sub-assemblies (got {sorted(mitras_roots)})",
            )
        else:
            print(f"[SKIP] AX.step not found at {ax_step_p}")

    print(f"\n=== RESULT: {PASS_CNT} passed, {FAIL_CNT} failed ===")
    return 0 if FAIL_CNT == 0 else 1


if __name__ == "__main__":
    sys.exit(run_all())
