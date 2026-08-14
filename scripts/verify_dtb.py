#!/usr/bin/env python3
"""检查 DTB 中与板载 Wi-Fi 相关的节点和 phandle，用于判断叠加层是否仍适用于当前内核。

用法:
  python3 verify_dtb.py <xxx.dtb>

输出:
  - mmc@fe2d0000 (SDIO 控制器) 的状态与关键属性
  - gpio2 / pcfg-pull-none / sdiom0-pins / sdiom1-pins 的 phandle
  - sdio-pwrseq 是否存在
"""
import struct
import sys


def parse(dtb_path):
    data = open(dtb_path, "rb").read()
    magic, total, off_struct, off_strings, off_rsv, ver, lastver, bootcpu, sizestr, sizestruct = (
        struct.unpack(">10I", data[:40])
    )
    assert magic == 0xD00DFEED, f"not a DTB: {dtb_path}"
    strings = data[off_strings : off_strings + sizestr]

    def s(off):
        e = strings.find(b"\0", off)
        return strings[off:e].decode("ascii", "replace")

    i, end = off_struct, off_struct + sizestruct
    stack, props, nodes, ph_to_path = [], {}, {}, {}
    dups = []

    def path():
        return "/" + "/".join(stack)

    while i < end:
        tok = struct.unpack(">I", data[i : i + 4])[0]
        i += 4
        if tok == 1:  # BEGIN_NODE
            e = data.find(b"\0", i)
            name = data[i:e].decode("ascii", "replace")
            i = (e + 1 + 3) & ~3
            stack.append(name)
            props = {}
        elif tok == 2:  # END_NODE
            cur = path()
            nodes[cur] = dict(props)
            if "phandle" in props:
                ph = struct.unpack(">I", props["phandle"])[0]
                if ph in ph_to_path:
                    dups.append((hex(ph), ph_to_path[ph], cur))
                ph_to_path[ph] = cur
            props = {}
            stack.pop()
        elif tok == 3:  # PROP
            plen, noff = struct.unpack(">II", data[i : i + 8])
            i += 8
            val = data[i : i + plen]
            i = (i + plen + 3) & ~3
            props[s(noff)] = val
        elif tok == 9:  # END
            break
    return nodes, ph_to_path, dups


def fmt(v):
    if len(v) == 0:
        return "(empty)"
    if len(v) % 4 == 0 and len(v) <= 16:
        words = struct.unpack(">%dI" % (len(v) // 4), v)
        if len(v) >= 4:
            return " ".join("0x%x" % w for w in words)
    try:
        return v.decode("ascii").strip("\0")
    except Exception:
        return v.hex()


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)
    nodes, ph_to_path, dups = parse(sys.argv[1])
    print("duplicate phandles:", dups or "none")

    is_overlay = any(p.startswith("//fragment@") for p in nodes)
    if is_overlay:
        print("提示: 这是叠加层(.dtbo)文件，不是完整 DTB。")
        print("      上面的节点检查会对完整 DTB(base+overlay 合成后)执行才有意义。")
        print("      可用 fdtoverlay 合成后检查: fdtoverlay -i base.dtb -o out.dtb xxx.dtbo")
        print("      或直接部署后检查设备的 /proc/device-tree/mmc@fe2d0000/status。")
        return

    targets = {
        "//mmc@fe2d0000": "SDIO 控制器",
        "//sdio-pwrseq": "上电时序",
        "//pinctrl/sdio/sdiom0-pins": "sdiom0 引脚组",
        "//pinctrl/sdio/sdiom1-pins": "sdiom1 引脚组",
        "//pinctrl/sdio/wifi-enable-h": "Wi-Fi 使能引脚组",
    }
    for p, label in targets.items():
        if p in nodes:
            print(f"== {label} {p} ==")
            for k, v in nodes[p].items():
                print(f"   {k} = {fmt(v)}")
        else:
            print(f"== {label} {p} == 不存在")

    for ph, label in [(0x138, "gpio2 (设备 DTB 常见值)"), (0x10A, "pcfg_pull_none (设备 DTB 常见值)")]:
        print(f"phandle 0x{ph:X} ({label}) -> {ph_to_path.get(ph, '??')}")


if __name__ == "__main__":
    main()
