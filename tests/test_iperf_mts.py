"""Offline regression suite. No traffic is sent to public servers."""
import contextlib
import csv
import io
import json
from pathlib import Path
import subprocess
import tempfile
import types
import unittest
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "iperf-mts.sh"
mts = types.ModuleType("mts")
exec(compile(SCRIPT.read_text().split("<<'PYTHON'\n", 1)[1].rsplit("\nPYTHON", 1)[0], str(SCRIPT), "exec"), mts.__dict__)

def row(mode="upload", proto="TCP"):
    return dict(code="msk", city="Москва", hostname="st.mtsws.net", address="127.0.0.1",
                ip_family=4, protocol=proto, mode=mode, streams=4 if proto=="TCP" else 1)

def summary(bps, ret=0):
    return {"bits_per_second":bps, "retransmits":ret, "bytes":12000000, "seconds":10}

def data(end):
    return json.dumps({"end":end})

class TestMTS(unittest.TestCase):
    def test_shell_syntax(self):
        subprocess.run(["bash","-n",str(SCRIPT)],check=True)
    def test_pipe(self):
        r=subprocess.run(["bash","-s","--","--version"],input=SCRIPT.read_text(),text=True,capture_output=True,check=True)
        self.assertEqual(r.stdout.strip(),mts.VERSION)
    def test_catalog(self):
        self.assertEqual(len(mts.SERVERS),15)
        self.assertEqual(mts.select_servers(mts.parse_args([]))[0][0],"msk")
        self.assertEqual(len(mts.select_servers(mts.parse_args(["--all"]))),15)
        self.assertEqual(len(mts.select_servers(mts.parse_args(["--server","433st.st.mtsws.net","--server","Москва"]))),1)
        self.assertEqual(mts.select_servers(mts.parse_args(["--server","spb"]))[0][0],"spb")
    def test_full(self):
        tasks=mts.tasks_for(mts.SERVERS[0],4,"127.0.0.1",mts.parse_args(["--full"]))
        self.assertEqual(len(tasks),7)
        self.assertEqual(len(mts.tasks_for(mts.SERVERS[0],4,"127.0.0.1",mts.parse_args(["--full","-P","1"]))),5)
        self.assertEqual(len(mts.tasks_for(mts.SERVERS[0],4,"127.0.0.1",mts.parse_args(["--bidir","--udp"]))),3)
    def test_tcp_upload(self):
        r=mts.interpret(data({"sum_sent":summary(100e6,15),"sum_received":summary(90e6),
            "streams":[{"sender":{"mean_rtt":3210}}]}),"",0,row())
        self.assertEqual((r["upload_mbps"],r["upload_sender_mbps"],r["upload_retransmits"],r["rtt_ms"]),(90,100,15,3.21))
    def test_tcp_reverse(self):
        r=mts.interpret(data({"sum_sent":summary(100e6,20),"sum_received":summary(91e6)}),"",0,row("download"))
        self.assertEqual((r["download_mbps"],r["download_retransmits"]),(91,20))
        self.assertNotIn("upload_mbps",r)
    def test_bidir(self):
        r=mts.interpret(data({"sum_sent":summary(100e6,10),"sum_received":summary(90e6),
            "sum_sent_bidir_reverse":summary(80e6,20),"sum_received_bidir_reverse":summary(70e6)}),"",0,row("bidir"))
        self.assertEqual((r["upload_mbps"],r["download_mbps"],r["upload_retransmits"],r["download_retransmits"]),(90,70,10,20))
    def test_udp(self):
        r=mts.interpret(data({"sum_sent":summary(100e6),"sum_received":{**summary(98e6),"lost_percent":2,"jitter_ms":0.2}}),"",0,row("upload","UDP"))
        self.assertEqual((r["upload_mbps"],r["udp_lost_percent"],r["udp_jitter_ms"]),(98,2,0.2))
    def test_udp_ambiguous(self):
        r=mts.interpret(data({"sum":{"bits_per_second":100e6,"lost_percent":1,"sender":True}}),"",0,row("upload","UDP"))
        self.assertEqual(r["status"],"UNSUPPORTED")
        self.assertNotIn("upload_mbps",r)
    def test_missing_data(self):
        for body in ("not json", data({"sum_sent":summary(100e6)})):
            r=mts.interpret(body,"",0,row())
            self.assertEqual(r["status"],"FAIL")
            self.assertIsNone(r.get("upload_mbps"))
    def test_zero_valid(self):
        r=mts.interpret(data({"sum_received":summary(0)}),"",0,row())
        self.assertEqual((r["status"],r["upload_mbps"]),("OK",0.0))
    def test_busy_variants(self):
        error="the server is busy running a test. try again later"
        for stdout,stderr,rc in [(json.dumps({"error":error}),"",1),("",error,1),(error,"",1),("",error,0)]:
            r=mts.interpret(stdout,stderr,rc,row())
            self.assertEqual(r["status"],"BUSY")
            self.assertNotIn("upload_mbps",r)
    def test_real_error(self):
        self.assertEqual(mts.interpret("","Connection refused",1,row())["status"],"REFUSED")
        self.assertEqual(mts.interpret("","",124,row())["status"],"TIMEOUT")
    def test_queue(self):
        a=mts.parse_args(["--retry-delay","1","--retries","2"])
        first=row(); second={**row(),"city":"Казань","code":"kaz"}
        calls=[]; seconds=[100.0]; rows=[]
        def run(task,attempt):
            calls.append((task["code"],attempt))
            return {**task,"status":"BUSY" if task["code"]=="msk" and attempt==1 else "OK"}
        with contextlib.redirect_stdout(io.StringIO()):
            mts.run_queue([first,second],a,run,rows,clock=lambda:seconds[0],sleep=lambda x:seconds.__setitem__(0,seconds[0]+x))
        self.assertEqual(calls,[("msk",1),("kaz",1),("msk",2)])
        self.assertEqual([r["status"] for r in rows],["OK","OK"])
    def test_permanent_busy(self):
        a=mts.parse_args(["--retry-delay","1","--retries","2"])
        seconds=[100.0]; rows=[]; attempts=[]
        def run(task,attempt):
            attempts.append(attempt)
            return {**task,"status":"BUSY"}
        with contextlib.redirect_stdout(io.StringIO()):
            mts.run_queue([row()],a,run,rows,clock=lambda:seconds[0],sleep=lambda x:seconds.__setitem__(0, seconds[0]+x))
        self.assertEqual(attempts,[1,2,3])
        self.assertEqual(rows[0]["status"],"BUSY")
        self.assertEqual(seconds[0],103.0)
    def test_full_mock_report(self):
        with tempfile.TemporaryDirectory() as d, contextlib.redirect_stdout(io.StringIO()) as capture:
            with patch.object(mts.shutil,"which",return_value="/mock/iperf3"), patch.object(mts,"resolve",return_value=("OK",["127.0.0.1"])), patch.object(mts,"ping",return_value=(2,0)), patch.object(mts,"output_of") as proc:
                proc.side_effect=lambda cmd,timeout: types.SimpleNamespace(stdout="iperf 3.test" if "--version" in cmd else data({"sum_sent":summary(100e6,10),"sum_received":summary(90e6)}),stderr="",returncode=0)
                self.assertEqual(mts.main(["-4","--out",d]),0)
            folder=next(Path(d).iterdir())
            with (folder/"summary.csv").open(encoding="utf-8") as file:
                results=list(csv.DictReader(file))
            self.assertEqual(len(results),2)
            self.assertEqual(results[0]["upload_mbps"],"90.0")
            self.assertTrue((folder/"summary.json").exists())
            self.assertIn("ИТОГОВАЯ СВОДКА",capture.getvalue())
            self.assertNotIn("\033",capture.getvalue())
    def test_dns_failure(self):
        with contextlib.redirect_stdout(io.StringIO()), patch.object(mts.shutil,"which",return_value="/mock/iperf3"), patch.object(mts,"resolve",return_value=("NO_DNS",[])):
            self.assertEqual(mts.main(["-6"]),1)

if __name__=="__main__":
    unittest.main()
