"""Persistent contract tests for the Aefos Python tools.

Stdlib only (no pip). Each tool is exercised as a REAL subprocess through its
documented contract: JSON in on stdin, JSON out on stdout, exit 0 = ok. Builds
its own fixtures (temp sqlite / xlsx / binary) under a scratch dir.

    python tests\\PyTools\\test_pytools.py      # exit code = failed tests
"""
import os
import sys
import json
import zipfile
import sqlite3
import tempfile
import subprocess
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
PYTOOLS = os.path.normpath(os.path.join(
    HERE, "..", "..", "MCP", "Source", "Tools", "pytools"))


def run_tool(tool_folder, payload):
    """Runs pytools/<tool_folder>/main.py with payload as JSON on stdin."""
    script = os.path.join(PYTOOLS, tool_folder, "main.py")
    proc = subprocess.run(
        [sys.executable, "-I", script],
        input=json.dumps(payload), capture_output=True, text=True,
        encoding="utf-8")
    out = None
    if proc.returncode == 0 and proc.stdout.strip():
        out = json.loads(proc.stdout)
    return out, proc.returncode, proc.stderr


class PyToolsContractTests(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp(prefix="pytools_test_")
        # SQLite fixture
        cls.db = os.path.join(cls.tmp, "test.db")
        con = sqlite3.connect(cls.db)
        con.execute("create table customers(id integer primary key, "
                    "name text, balance real)")
        con.execute("create table orders(order_id integer, total numeric)")
        con.commit()
        con.close()
        # Binary fixture
        cls.blob = os.path.join(cls.tmp, "blob.bin")
        with open(cls.blob, "wb") as f:
            f.write(b"ABC")
        # Minimal .xlsx fixture (inline strings, single sheet)
        cls.xlsx = os.path.join(cls.tmp, "loc.xlsx")
        sheet = (
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            '<worksheet xmlns="http://schemas.openxmlformats.org/'
            'spreadsheetml/2006/main"><sheetData>'
            '<row r="1"><c r="A1" t="inlineStr"><is><t>key</t></is></c>'
            '<c r="B1" t="inlineStr"><is><t>value</t></is></c></row>'
            '<row r="2"><c r="A2" t="inlineStr"><is><t>Hello</t></is></c>'
            '<c r="B2" t="inlineStr"><is><t>Ola</t></is></c></row>'
            '<row r="3"><c r="A3" t="inlineStr"><is><t>Bye</t></is></c>'
            '<c r="B3" t="inlineStr"><is><t>Tchau</t></is></c></row>'
            '</sheetData></worksheet>')
        with zipfile.ZipFile(cls.xlsx, "w") as z:
            z.writestr("xl/worksheets/sheet1.xml", sheet.encode("utf-8"))

    @classmethod
    def tearDownClass(cls):
        import shutil
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def test_echo_upper(self):
        out, rc, _ = run_tool("echo_upper", {"text": "hi"})
        self.assertEqual(rc, 0)
        self.assertEqual(out["result"], "HI")

    def test_db_schema(self):
        out, rc, err = run_tool("db_schema_to_delphi",
                                {"sqlite_path": self.db,
                                 "unit_name": "Domain.Entities"})
        self.assertEqual(rc, 0, err)
        self.assertEqual(out["inject"], "new_unit")
        self.assertEqual(out["table_count"], 2)
        self.assertIn("TCustomers = class", out["source"])
        self.assertIn("property Balance: Double", out["source"])
        self.assertIn("property Name: string", out["source"])
        self.assertIn("TOrders = class", out["source"])

    def test_db_schema_missing_path(self):
        out, rc, _ = run_tool("db_schema_to_delphi",
                              {"sqlite_path": "nope.db"})
        self.assertNotEqual(rc, 0)  # graceful non-zero, not a crash

    def test_generate_crc_table(self):
        out, rc, err = run_tool("generate_crc_table", {})
        self.assertEqual(rc, 0, err)
        self.assertEqual(out["inject"], "at_cursor")
        # Canonical CRC-32 table: entry[1] = 0x77073096.
        self.assertIn("$77073096", out["source"])
        self.assertIn("array[0..255] of Cardinal", out["source"])

    def test_embed_bytes(self):
        out, rc, err = run_tool("embed_file_as_const",
                                {"file_path": self.blob, "const_name": "cBlob"})
        self.assertEqual(rc, 0, err)
        self.assertEqual(out["byte_count"], 3)
        self.assertIn("$41, $42, $43", out["source"])
        self.assertIn("cBlob: array[0..2] of Byte", out["source"])

    def test_embed_base64(self):
        out, rc, err = run_tool("embed_file_as_const",
                                {"file_path": self.blob, "format": "base64"})
        self.assertEqual(rc, 0, err)
        self.assertIn("'QUJD'", out["source"])  # base64 of b"ABC"

    def test_excel_to_resourcestrings(self):
        out, rc, err = run_tool("excel_to_resourcestrings",
                                {"xlsx_path": self.xlsx, "unit_name": "App.Loc"})
        self.assertEqual(rc, 0, err)
        self.assertEqual(out["inject"], "new_unit")
        self.assertEqual(out["entry_count"], 2)  # header row skipped
        self.assertIn("Hello = 'Ola';", out["source"])
        self.assertIn("Bye = 'Tchau';", out["source"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
