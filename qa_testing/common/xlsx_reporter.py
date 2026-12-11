"""Pure-Python OOXML (.xlsx) report generator and verifier for SkinGlow AI QA suites."""

from __future__ import annotations

from collections import Counter
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
import re
from typing import Iterable, Sequence
import zipfile
from xml.sax.saxutils import escape

VALID_STATUSES = ("PASSED", "FAILED", "BLOCKED", "NOT_EXECUTED")
VALID_PRIORITIES = ("Critical", "High", "Medium", "Low")

_INVALID_XML_CHARS = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")

HEADERS = [
    "ID",
    "Category",
    "Scenario",
    "Steps",
    "Test Data",
    "Expected Result",
    "Actual Result",
    "Status",
    "Priority",
]

COLUMN_WIDTHS = [14, 24, 38, 46, 36, 40, 44, 16, 12]


def _clean_text(value: object) -> str:
    text = "" if value is None else str(value)
    return _INVALID_XML_CHARS.sub("", text)


def _col_letter(idx_zero_based: int) -> str:
    n = idx_zero_based + 1
    out = ""
    while n > 0:
        n, rem = divmod(n - 1, 26)
        out = chr(65 + rem) + out
    return out


def _estimate_row_height(values: Sequence[str], widths: Sequence[int], min_height: float = 20.0) -> float:
    max_lines = 1
    for val, col_w in zip(values, widths):
        eff_w = max(8, col_w - 2)
        lines = 0
        for line in val.splitlines() or [""]:
            lines += max(1, (len(line) + eff_w - 1) // eff_w)
        if lines > max_lines:
            max_lines = lines
    return min(180.0, max(min_height, max_lines * 14.5 + 8.0))


@dataclass
class TestCaseRecord:
    """Single standardized QA test case row for Excel reporting."""

    id: str
    category: str
    scenario: str
    steps: str
    test_data: str
    expected_result: str
    actual_result: str = "Pending execution."
    status: str = "NOT_EXECUTED"
    priority: str = "Medium"
    extra: dict = field(default_factory=dict, repr=False)

    def __post_init__(self) -> None:
        if self.status not in VALID_STATUSES:
            raise ValueError(f"Unsupported status '{self.status}' for {self.id}")
        if self.priority not in VALID_PRIORITIES:
            raise ValueError(f"Unsupported priority '{self.priority}' for {self.id}")

    def as_row(self) -> list[str]:
        return [
            self.id,
            self.category,
            self.scenario,
            self.steps,
            self.test_data,
            self.expected_result,
            self.actual_result,
            self.status,
            self.priority,
        ]


# Style indexes aligned with _STYLES_XML below:
# 0 = Default body
# 1 = Header (Sage #4F705D, bold white)
# 2 = Odd-row body (White #FFFFFF)
# 3 = Even-row body (Warm Ivory #FBF8F3)
# 4 = Title banner (Deep Sage #25372D, bold white 14pt)
# 5 = Section header (Lavender Mist #F4F1F8, bold charcoal)
# 6 = Status PASSED (Green #E6F2EB fill, #2E6B4B bold)
# 7 = Status FAILED (Rose #FBEAEA fill, #C24B4B bold)
# 8 = Status BLOCKED (Amber #FAF1E2 fill, #A96E24 bold)
# 9 = Status NOT_EXECUTED (Stone #EFEAE0 fill, #52565A bold)
# 10 = Bold ID / Metric Label

_STATUS_STYLE = {
    "PASSED": 6,
    "FAILED": 7,
    "BLOCKED": 8,
    "NOT_EXECUTED": 9,
}

_STYLES_XML = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="8">
    <font><sz val="10"/><color rgb="FF1E2022"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><b/><sz val="14"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><b/><sz val="11"/><color rgb="FF1E2022"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF2E6B4B"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FFC24B4B"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FFA96E24"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF52565A"/><name val="Calibri"/></font>
  </fonts>
  <fills count="10">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF4F705D"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFBF8F3"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF25372D"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFF4F1F8"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFE6F2EB"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFBEAEA"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFAF1E2"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFEFEAE0"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FFD9D3C7"/></left>
      <right style="thin"><color rgb="FFD9D3C7"/></right>
      <top style="thin"><color rgb="FFD9D3C7"/></top>
      <bottom style="thin"><color rgb="FFD9D3C7"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
  </cellStyleXfs>
  <cellXfs count="11">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="3" borderId="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="4" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="3" fillId="5" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="center"/></xf>
    <xf numFmtId="0" fontId="4" fillId="6" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="5" fillId="7" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="6" fillId="8" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="7" fillId="9" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
    <xf numFmtId="0" fontId="3" fillId="3" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>
  </cellXfs>
  <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
</styleSheet>
"""


def _inline_cell(ref: str, value: str, style_idx: int) -> str:
    cleaned = _clean_text(value)
    preserve = ' xml:space="preserve"' if (cleaned.startswith(" ") or cleaned.endswith(" ") or "\n" in cleaned) else ""
    return f'<c r="{ref}" t="inlineStr" s="{style_idx}"><is><t{preserve}>{escape(cleaned)}</t></is></c>'


def _num_cell(ref: str, value: int | float, style_idx: int) -> str:
    return f'<c r="{ref}" s="{style_idx}"><v>{value}</v></c>'


def _build_summary_sheet_xml(
    suite_name: str,
    suite_description: str,
    execution_notes: str,
    cases: Sequence[TestCaseRecord],
) -> str:
    status_counts = Counter(c.status for c in cases)
    priority_counts = Counter(c.priority for c in cases)
    category_stats: dict[str, Counter] = {}
    for c in cases:
        category_stats.setdefault(c.category, Counter())[c.status] += 1

    total = len(cases)
    executed = total - status_counts["NOT_EXECUTED"] - status_counts["BLOCKED"]
    pass_rate = f"{(status_counts['PASSED'] / total * 100):.1f}%" if total else "0.0%"
    exec_pass_rate = f"{(status_counts['PASSED'] / executed * 100):.1f}%" if executed > 0 else "N/A (0 executed)"
    now_str = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")

    rows_xml: list[str] = []
    r = 1

    def add_row(cells: list[str], height: float = 22.0) -> None:
        nonlocal r
        rows_xml.append(f'<row r="{r}" ht="{height:.1f}" customHeight="1">{"".join(cells)}</row>')
        r += 1

    add_row([_inline_cell(f"A{r}", f"SkinGlow AI — {suite_name}", 4), _inline_cell(f"B{r}", "", 4), _inline_cell(f"C{r}", "", 4), _inline_cell(f"D{r}", "", 4), _inline_cell(f"E{r}", "", 4), _inline_cell(f"F{r}", "", 4)], height=32.0)
    meta_rows = [
        ("Suite Description", suite_description),
        ("Repository", "https://github.com/enihaarul-maker/SkinGlow-AI"),
        ("Generated Timestamp", now_str),
        ("Execution Environment Notes", execution_notes),
    ]
    for label, val in meta_rows:
        add_row([_inline_cell(f"A{r}", label, 10), _inline_cell(f"B{r}", val, 2)], height=_estimate_row_height([val], [75], min_height=22.0))

    r += 1
    add_row([_inline_cell(f"A{r}", "Status Overview", 5), _inline_cell(f"B{r}", "Count", 5), _inline_cell(f"C{r}", "Notes", 5)], height=24.0)
    summary_rows = [
        ("Total Test Cases", total, 10, "Exact 300-case suite specification"),
        ("PASSED", status_counts["PASSED"], 6, "Executed cleanly and matched Expected Result"),
        ("FAILED", status_counts["FAILED"], 7, "Executed cleanly and detected a real assertion/hardening gap"),
        ("BLOCKED", status_counts["BLOCKED"], 8, "Requires external tool, Android device/emulator, SMTP, or unavailable runtime"),
        ("NOT_EXECUTED", status_counts["NOT_EXECUTED"], 9, "Generated prior to test run or skipped"),
        ("Overall Pass Rate (of 300)", pass_rate, 2, "PASSED / 300"),
        ("Executed Pass Rate", exec_pass_rate, 2, "PASSED / (PASSED + FAILED)"),
    ]
    for label, val, st, note in summary_rows:
        v_cell = _num_cell(f"B{r}", val, st) if isinstance(val, int) else _inline_cell(f"B{r}", val, st)
        add_row([_inline_cell(f"A{r}", label, 10), v_cell, _inline_cell(f"C{r}", note, 2)], height=22.0)

    r += 1
    add_row([_inline_cell(f"A{r}", "Priority Distribution", 5), _inline_cell(f"B{r}", "Count", 5)], height=24.0)
    for prio in VALID_PRIORITIES:
        add_row([_inline_cell(f"A{r}", prio, 10), _num_cell(f"B{r}", priority_counts[prio], 2)], height=20.0)

    r += 1
    add_row([
        _inline_cell(f"A{r}", "Category Breakdown", 1),
        _inline_cell(f"B{r}", "Total", 1),
        _inline_cell(f"C{r}", "PASSED", 1),
        _inline_cell(f"D{r}", "FAILED", 1),
        _inline_cell(f"E{r}", "BLOCKED", 1),
        _inline_cell(f"F{r}", "NOT_EXECUTED", 1),
    ], height=24.0)
    for cat_idx, (cat, counts) in enumerate(category_stats.items()):
        row_style = 2 if cat_idx % 2 == 0 else 3
        cat_total = sum(counts.values())
        add_row([
            _inline_cell(f"A{r}", cat, row_style),
            _num_cell(f"B{r}", cat_total, row_style),
            _num_cell(f"C{r}", counts["PASSED"], 6 if counts["PASSED"] else row_style),
            _num_cell(f"D{r}", counts["FAILED"], 7 if counts["FAILED"] else row_style),
            _num_cell(f"E{r}", counts["BLOCKED"], 8 if counts["BLOCKED"] else row_style),
            _num_cell(f"F{r}", counts["NOT_EXECUTED"], 9 if counts["NOT_EXECUTED"] else row_style),
        ], height=21.0)

    cols_xml = (
        '<cols>'
        '<col min="1" max="1" width="32" customWidth="1"/>'
        '<col min="2" max="2" width="16" customWidth="1"/>'
        '<col min="3" max="3" width="44" customWidth="1"/>'
        '<col min="4" max="4" width="14" customWidth="1"/>'
        '<col min="5" max="5" width="14" customWidth="1"/>'
        '<col min="6" max="6" width="16" customWidth="1"/>'
        '</cols>'
    )
    return (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetViews><sheetView workbookViewId="0"/></sheetViews>'
        '<sheetFormatPr defaultRowHeight="20"/>'
        f"{cols_xml}"
        f'<sheetData>{"".join(rows_xml)}</sheetData>'
        '<mergeCells count="1"><mergeCell ref="A1:F1"/></mergeCells>'
        '</worksheet>'
    )


def _build_cases_sheet_xml(cases: Sequence[TestCaseRecord]) -> str:
    cols_xml = "<cols>" + "".join(
        f'<col min="{i + 1}" max="{i + 1}" width="{w}" customWidth="1"/>'
        for i, w in enumerate(COLUMN_WIDTHS)
    ) + "</cols>"

    rows_xml: list[str] = []
    header_cells = "".join(
        _inline_cell(f"{_col_letter(c)}{1}", h, 1) for c, h in enumerate(HEADERS)
    )
    rows_xml.append(f'<row r="1" ht="26" customHeight="1">{header_cells}</row>')

    for idx, case in enumerate(cases):
        row_num = idx + 2
        row_vals = case.as_row()
        base_style = 2 if idx % 2 == 0 else 3
        ht = _estimate_row_height(row_vals, COLUMN_WIDTHS, min_height=22.0)
        cells: list[str] = []
        for col_idx, val in enumerate(row_vals):
            ref = f"{_col_letter(col_idx)}{row_num}"
            if col_idx == 7:
                style_idx = _STATUS_STYLE[val]
            elif col_idx == 0:
                style_idx = 10
            else:
                style_idx = base_style
            cells.append(_inline_cell(ref, val, style_idx))
        rows_xml.append(f'<row r="{row_num}" ht="{ht:.1f}" customHeight="1">{"".join(cells)}</row>')

    last_row = max(2, len(cases) + 1)
    return (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetViews><sheetView tabSelected="1" workbookViewId="0">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews>'
        '<sheetFormatPr defaultRowHeight="22"/>'
        f"{cols_xml}"
        f'<sheetData>{"".join(rows_xml)}</sheetData>'
        f'<autoFilter ref="A1:I{last_row}"/>'
        '</worksheet>'
    )


def write_xlsx_report(
    output_path: str | Path,
    suite_name: str,
    suite_description: str,
    execution_notes: str,
    cases: Sequence[TestCaseRecord],
) -> Path:
    """Write a complete two-tab styled OOXML Excel (.xlsx) report."""
    out = Path(output_path)
    out.parent.mkdir(parents=True, exist_ok=True)

    content_types = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>'
    )
    root_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>'
    )
    workbook_xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets>'
        '<sheet name="Summary" sheetId="1" r:id="rId1"/>'
        '<sheet name="Test_Cases" sheetId="2" r:id="rId2"/>'
        '</sheets>'
        '</workbook>'
    )
    workbook_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
        '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>'
    )

    sheet1_xml = _build_summary_sheet_xml(suite_name, suite_description, execution_notes, cases)
    sheet2_xml = _build_cases_sheet_xml(cases)

    with zipfile.ZipFile(out, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("[Content_Types].xml", content_types)
        zf.writestr("_rels/.rels", root_rels)
        zf.writestr("xl/workbook.xml", workbook_xml)
        zf.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        zf.writestr("xl/styles.xml", _STYLES_XML)
        zf.writestr("xl/worksheets/sheet1.xml", sheet1_xml)
        zf.writestr("xl/worksheets/sheet2.xml", sheet2_xml)

    return out


def summarize_xlsx_report(path: str | Path) -> dict:
    """Validate OOXML structure and extract exact test-case counts from Test_Cases."""
    import xml.etree.ElementTree as ET

    p = Path(path)
    ns = {"main": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
    with zipfile.ZipFile(p, "r") as zf:
        assert "xl/worksheets/sheet2.xml" in zf.namelist()
        root = ET.fromstring(zf.read("xl/worksheets/sheet2.xml"))

    rows = root.findall(".//main:sheetData/main:row", ns)
    counts = Counter()
    ids: list[str] = []
    for row in rows[1:]:  # skip header row
        cells = row.findall("main:c", ns)
        if len(cells) >= 8:
            case_id = cells[0].findtext("main:is/main:t", default="", namespaces=ns)
            status = cells[7].findtext("main:is/main:t", default="", namespaces=ns)
            ids.append(case_id)
            counts[status] += 1

    return {
        "file": str(p),
        "total": len(ids),
        "first_id": ids[0] if ids else None,
        "last_id": ids[-1] if ids else None,
        "counts": {k: counts[k] for k in VALID_STATUSES},
    }
