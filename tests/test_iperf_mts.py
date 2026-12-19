"""Offline regression suite. No traffic is sent to public servers."""
import contextlib
import csv
import io
import json
import re
import os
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
    def test_profiles(self):
        for name,count in (("quick",1),("standard",3),("full",7),("max",13)):
            a=mts.parse_args(["--"+name,"-4","--all"])
            plan=mts.plan_tasks(mts.SERVERS,a)
            self.assertEqual(len(plan),15*count)
            self.assertTrue(all(x["mode"]=="bidir" for x in plan[:15]))
            self.assertEqual(len(set(x["code"] for x in plan[:15])),15)
        a=mts.parse_args(["--max","--udp-rate","100M","-4"])
        plan=mts.plan_tasks(mts.SERVERS[:1],a)
        self.assertEqual({x["udp_rate"] for x in plan if x["protocol"]=="UDP"},{"50000000","100000000"})
    def test_menu_defaults(self):
        with contextlib.redirect_stdout(io.StringIO()):
            a=mts.interactive_menu(io.StringIO("\n"*10))
        self.assertEqual(a.profile,"standard")
        self.assertEqual(mts.select_servers(a)[0][0],"msk")
        self.assertEqual(a.time,10)
    def test_menu_manual_regions(self):
        # Geography, selection, family, quick, seconds, streams, retries, ICMP, output, start.
        with contextlib.redirect_stdout(io.StringIO()):
            a=mts.interactive_menu(io.StringIO("4\n1,3,10-12\n2\n1\n3\n2\n1\n2\n1\n1\n"))
        self.assertEqual([x[0] for x in mts.select_servers(a)],["msk","spb","nsk","irk","ykt"])
        self.assertEqual((a.family,a.time,a.parallel,a.retries,a.no_ping),(4,3,2,1,True))
    def test_menu_cancel(self):
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(KeyboardInterrupt):
            mts.interactive_menu(io.StringIO("q\n"))
    def test_stream(self):
        events=[{"event":"start","data":{}},{"event":"interval","data":{"sum":summary(100e6)}},
                {"event":"end","data":{"sum_sent":summary(100e6),"sum_received":summary(90e6)}}]
        seen=[]
        command=[mts.sys.executable,"-c","import sys; print(sys.argv[1], flush=True); print('debug',file=sys.stderr)","\n".join(map(json.dumps,events))]
        stdout,stderr,rc,raw=mts.stream_run(command,5,seen.append)
        self.assertEqual(rc,0)
        self.assertIn("debug",stderr)
        self.assertEqual(len(seen),1)
        self.assertEqual(mts.interpret(stdout,stderr,rc,row())["upload_mbps"],90)
        self.assertEqual(len(raw.splitlines()),3)
    def test_speed_before_icmp(self):
        calls=[]
        def proc(cmd,timeout):
            if "--version" in cmd:
                return types.SimpleNamespace(stdout="iperf 3.test",stderr="",returncode=0)
            calls.append("speed")
            return types.SimpleNamespace(stdout=data({"sum_sent":summary(100e6),"sum_received":summary(90e6),
                "sum_sent_bidir_reverse":summary(90e6),"sum_received_bidir_reverse":summary(80e6)}),stderr="",returncode=0)
        with contextlib.redirect_stdout(io.StringIO()), patch.object(mts.shutil,"which",return_value="/mock/iperf3"), patch.object(mts,"resolve",side_effect=lambda h,f:(calls.append("dns") or ("OK",["192.0.2.1"]))), patch.object(mts,"ping",side_effect=lambda h,f:(calls.append("ping") or (1,0))), patch.object(mts,"output_of",side_effect=proc):
            self.assertEqual(mts.main(["--quick","--server","msk","--server","spb","-4"]),0)
        self.assertEqual(calls,["dns","speed","dns","speed","ping","ping"])
    def test_progress_grid(self):
        for width in (79,112):
            with contextlib.redirect_stdout(io.StringIO()) as capture, patch.object(mts,"WIDTH",width), patch.object(mts,"LIVE",False):
                progress=mts.Progress()
                self.assertFalse(progress.table.vertical)
                for i,mode in enumerate(("bidir","upload","download"),1):
                    r={**row(mode),"city":"Петропавловск-Камчатский","status":"OK","upload_mbps":1035.2,"download_mbps":975.8}
                    progress.done(r,i)
                progress.finish()
            points=[tuple(i for i,c in enumerate(l) if c=="│") for l in capture.getvalue().splitlines() if "│" in l]
            self.assertTrue(all(x==points[0] for x in points))
            self.assertTrue(all(len(l)==width for l in capture.getvalue().splitlines()))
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
                proc.side_effect=lambda cmd,timeout: types.SimpleNamespace(stdout="iperf 3.test" if "--version" in cmd else data({"sum_sent":summary(100e6,10),"sum_received":summary(90e6),"sum_sent_bidir_reverse":summary(90e6,12),"sum_received_bidir_reverse":summary(80e6)}),stderr="",returncode=0)
                self.assertEqual(mts.main(["-4","--out",d]),0)
            folder=next(Path(d).iterdir())
            with (folder/"summary.csv").open(encoding="utf-8") as file:
                results=list(csv.DictReader(file))
            self.assertEqual(len(results),3)
            self.assertEqual(results[0]["upload_mbps"],"90.0")
            self.assertTrue((folder/"summary.json").exists())
            self.assertIn("ИТОГОВАЯ СВОДКА",capture.getvalue())
            self.assertNotIn("\033",capture.getvalue())
    def test_dns_failure(self):
        with contextlib.redirect_stdout(io.StringIO()), patch.object(mts.shutil,"which",return_value="/mock/iperf3"), patch.object(mts,"resolve",return_value=("NO_DNS",[])):
            self.assertEqual(mts.main(["-6"]),1)

    def test_table_width_and_colors(self):
        for terminal in (38, 60, 79, 112):
            with self.subTest(terminal=terminal), contextlib.redirect_stdout(io.StringIO()) as capture, patch.object(mts,"COLOR",True):
                t=mts.Table(["Город","IP","Адрес / DNS","RTT, мс","Потери"],[24,4,39,9,9],[13,4,13,7,7],right=(3,4),width=terminal)
                t.start()
                t.row(["Москва","IPv4",("192.0.2.1","32"),"1,35","0,0%"])
                t.row(["Петропавловск-Камчатский","IPv6",("2001:db8:ffff:ffff:ffff:ffff:ffff:ffff","32"),("Нет отв.","33"),"100,0%"])
                t.finish()
            lines=[re.sub(r"\x1b\[[0-9;]*m","",l) for l in capture.getvalue().splitlines()]
            self.assertTrue(all(mts.visible_width(l)<=terminal for l in lines),lines)
            if not t.vertical:
                positions=[tuple(i for i,c in enumerate(l) if c=="│") for l in lines if "│" in l]
                self.assertTrue(all(p==positions[0] for p in positions))
                self.assertEqual(len(set(map(mts.visible_width,lines))),1)
    def test_ping_loss(self):
        output="3 packets transmitted, 0 received, 100% packet loss, time 2000ms"
        with patch.object(mts.shutil,"which",return_value="/mock/ping"), patch.object(mts,"output_of",return_value=types.SimpleNamespace(stdout=output)):
            self.assertEqual(mts.ping("192.0.2.1",4),(None,100))
    def test_ping_partial_timeout(self):
        error=subprocess.TimeoutExpired("ping",6,output=b"3 packets transmitted, 0 received, 100% packet loss")
        with patch.object(mts.shutil,"which",return_value="/mock/ping"), patch.object(mts,"output_of",side_effect=error):
            self.assertEqual(mts.ping("192.0.2.1",4),(None,100))
    def test_full_report_terminal_width(self):
        def proc(cmd,timeout):
            if "--version" in cmd:
                return types.SimpleNamespace(stdout="iperf 3.test",stderr="",returncode=0)
            end={"sum_sent":summary(100e6,10000000),"sum_received":summary(90e6),
                 "sum_sent_bidir_reverse":summary(90e6,10000000),"sum_received_bidir_reverse":summary(80e6)}
            if "-u" in cmd:
                end["sum_received"].update(lost_percent=0.1,jitter_ms=0.2)
            return types.SimpleNamespace(stdout=data(end),stderr="",returncode=0)
        for cols in (48,60,80,120):
            with self.subTest(cols=cols), contextlib.redirect_stdout(io.StringIO()) as capture, patch.dict(os.environ,{"COLUMNS":str(cols)}), patch.object(mts.shutil,"which",return_value="/mock/tool"), patch.object(mts,"resolve",side_effect=lambda host,fam:("OK",["192.0.2.1" if fam==4 else "2001:db8:ffff:ffff:ffff:ffff:ffff:ffff"])), patch.object(mts,"ping",return_value=(None,100)), patch.object(mts,"output_of",side_effect=proc):
                self.assertEqual(mts.main(["--full","--server","msk","--server","pk"]),0)
            lines=capture.getvalue().splitlines()
            too_long=[l for l in lines if mts.visible_width(l)>max(25,min(112,cols-1))]
            self.assertFalse(too_long,too_long)
            self.assertIn("Адрес / DNS",capture.getvalue())
            self.assertIn("100,0%",capture.getvalue())

if __name__=="__main__":
    unittest.main()
