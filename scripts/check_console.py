#!/usr/bin/env python3
"""Parse the ST-LINK console log and write the xu6 preburn report."""

import sys

BEGIN = "==== XU6 PRODUCTION PREBURN BEGIN ===="
REQUIRED = (
    "PROJECT",
    "CHIP_DETAIL",
    "IS_STM32G474",
    "FLASH_SIZE_KB",
    "SRAM_SIZE_KB",
    "PREBURN_RESULT",
)


def last_report(text):
    parts = text.split(BEGIN)
    if len(parts) < 2:
        return None
    block = parts[-1]
    fields = {}
    for raw in block.splitlines():
        line = raw.strip()
        if line.startswith("==== XU6 PRODUCTION PREBURN"):
            break
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        fields[key.strip()] = value.strip()
    return fields


def main():
    log_path = sys.argv[1]
    report_path = sys.argv[2]
    text = open(log_path, "r", encoding="utf-8", errors="replace").read()
    fields = last_report(text)
    lines = []
    code = 0

    if "xu6" not in text:
        lines.append("專案標記 xu6: 無")
        lines.append("說明: ST-LINK console 日誌裡沒有 xu6。")
        code = 3
    elif fields is None:
        lines.append("專案標記 xu6: 有")
        lines.append("說明: 有 xu6 字樣，但沒有完整的預燒報告。")
        code = 4
    else:
        missing = [key for key in REQUIRED if key not in fields]
        if missing:
            lines.append("專案標記 xu6: 有")
            lines.append("缺少欄位: " + ", ".join(missing))
            code = 4
        else:
            g474 = fields["IS_STM32G474"]
            if g474 == "NO":
                g474_text = "否"
            elif g474 == "FAMILY":
                g474_text = "屬於 G474 所在系列（DEV_ID 0x469），無法單靠 IDCODE 唯一確認就是 STM32G474"
            else:
                g474_text = g474
            result = fields["PREBURN_RESULT"]
            lines.extend(
                [
                    "專案標記 xu6: 有",
                    "PROJECT: " + fields["PROJECT"],
                    "晶片: " + fields["CHIP_DETAIL"],
                    "是否 STM32G474: " + g474_text,
                    "DEV_ID: " + fields.get("DEV_ID", ""),
                    "REV_ID: " + fields.get("REV_ID", ""),
                    "CORE: " + fields.get("CORE", ""),
                    "CPUID: " + fields.get("CPUID", ""),
                    "Flash: " + fields["FLASH_SIZE_KB"] + " KB",
                    "SRAM: " + fields["SRAM_SIZE_KB"] + " KB（依系列對照，不是暫存器讀值）",
                    "CCM: " + fields.get("CCM_SIZE_KB", "") + (" KB" if fields.get("CCM_SIZE_KB", "") not in ("", "NA") else ""),
                    "封裝: " + fields.get("PACKAGE", "") + " (" + fields.get("PACKAGE_CODE", "") + ")",
                    "UID: " + fields.get("UID", ""),
                    "預燒結果: " + result,
                ]
            )
            if fields["PROJECT"] != "xu6" or result != "PASS":
                code = 5

    report = "\n".join(lines) + "\n"
    with open(report_path, "w", encoding="utf-8") as handle:
        handle.write(report)
    sys.stdout.write(report)
    return code


if __name__ == "__main__":
    sys.exit(main())
