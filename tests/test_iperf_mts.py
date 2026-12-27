"""Offline regression suite. No traffic is sent to public servers."""
import contextlib
import errno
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
exec(compile(SCRIPT.read_text(encoding="utf-8").split("<<'PYTHON'\n", 1)[1].rsplit("\nPYTHON", 1)[0], str(SCRIPT), "exec"), mts.__dict__)

def network(v4="ready",v6="ready"):
    return {f:{"state":state,"source":None,"dev":None,"addresses":[]} for f,state in ((4,v4),(6,v6))}

def row(mode="upload", proto="TCP"):
    return dict(code="msk", city="Москва", hostname="st.mtsws.net", address="127.0.0.1",
                ip_family=4, protocol=proto, mode=mode, streams=4 if proto=="TCP" else 1)

def summary(bps, ret=0):
    return {"bits_per_second":bps, "retransmits":ret, "bytes":12000000, "seconds":10}

def data(end):
    return json.dumps({"end":end})

class TestMTS(unittest.TestCase):
    def setUp(self):
        mts.LANGUAGE="ru"
        mts.COLOR=False
        mts.WIDTH=79
        mts.LIVE=False
    def test_target_ipv6_alternate(self):
        default="2001:4860:4860::8888"
        alternate="2001:4860:4860::8844"
        net=network()
        net[6].update(source=default,dev="eth0",addresses=[
            {"address":default,"dev":"eth0"},{"address":alternate,"dev":"eth0"},
            {"address":"2606:4700:4700::1111","dev":"tun0"}])
        route=types.SimpleNamespace(stdout=json.dumps([{"prefsrc":default,"dev":"eth0"}]),returncode=0)
        with patch.object(mts.shutil,"which",return_value="/mock/ip"),patch.object(mts,"output_of",return_value=route),patch.object(mts,"probe",side_effect=[("TIMEOUT",None,""),("OK",1,"")]) as probe:
            self.assertEqual(mts.choose_ipv6_source("2001:db8::1",3333,net),alternate)
            self.assertEqual(probe.call_args_list[-1].args,("2001:db8::1",3333,6,alternate))
        with patch.object(mts.shutil,"which",return_value="/mock/ip"),patch.object(mts,"output_of",return_value=route),patch.object(mts,"probe",return_value=("OK",1,"")) as probe:
            self.assertIsNone(mts.choose_ipv6_source("2001:db8::1",3333,net))
            self.assertEqual(probe.call_count,1)
    def test_source_binding(self):
        a=mts.parse_args(["-6","--quick","--source-ipv6","2001:db8::2"])
        task={**row(),"ip_family":6,"address":"2001:db8::1"}
        response=types.SimpleNamespace(stdout=data({"sum_sent":summary(100e6),"sum_received":summary(90e6)}),stderr="",returncode=0)
        with patch.object(mts,"output_of",return_value=response) as proc:
            result=mts.test_task(task,a,1,None)
        command=proc.call_args.args[0]
        self.assertEqual(command[command.index("-B")+1],"2001:db8::2")
        self.assertEqual(result["source_bind"],"2001:db8::2")
        with patch.object(mts,"probe",return_value=("OK",1,"")) as probe:
            mts.test_task({**task,"mode":"check"},a,1,None)
        probe.assert_called_once_with("2001:db8::1",a.port,6,"2001:db8::2")
        with patch.object(mts.shutil,"which",return_value="/mock/ping"),patch.object(mts,"output_of",return_value=types.SimpleNamespace(stdout="")) as proc:
            mts.ping("2001:db8::1",6,"2001:db8::2")
        self.assertIn("-I",proc.call_args.args[0])
        self.assertIn("2001:db8::2",proc.call_args.args[0])
    @unittest.skipIf(os.name == "nt", "POSIX bash/pipe selectors required")
    def test_shell_syntax(self):
        subprocess.run(["bash","-n",str(SCRIPT)],check=True)
    @unittest.skipIf(os.name == "nt", "POSIX bash/pipe selectors required")
    def test_pipe(self):
        r=subprocess.run(["bash","-s","--","--version"],input=SCRIPT.read_text(encoding="utf-8"),text=True,encoding="utf-8",capture_output=True,check=True)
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
        with contextlib.redirect_stdout(io.StringIO()) as capture:
            a=mts.interactive_menu(io.StringIO("\n"*6),network())
        self.assertEqual(a.profile,"standard")
        self.assertEqual(mts.select_servers(a)[0][0],"msk")
        self.assertEqual(a.time,10)
        self.assertEqual(a.family,0)
        self.assertNotIn("┌",capture.getvalue())
        self.assertIn("6 зам.",capture.getvalue())
    def test_menu_manual_regions(self):
        # Geography, selection, family, quick, custom, seconds, streams, Z, omit, retries, pause, report, start.
        with contextlib.redirect_stdout(io.StringIO()):
            a=mts.interactive_menu(io.StringIO("4\n1,3,10-12\n2\n1\n2\n3\n2\n1\n0\n1\n15\n3\n1\n"),network())
        self.assertEqual([x[0] for x in mts.select_servers(a)],["msk","spb","nsk","irk","ykt"])
        self.assertEqual((a.family,a.time,a.parallel,a.retries,a.no_ping),(4,3,2,1,True))
    def test_menu_cancel(self):
        with contextlib.redirect_stdout(io.StringIO()), self.assertRaises(KeyboardInterrupt):
            mts.interactive_menu(io.StringIO("q\n"),network())
    def test_menu_back_and_auto(self):
        # Move back from IP to geography, then choose the automatic IPv4-only route.
        with contextlib.redirect_stdout(io.StringIO()) as capture:
            a=mts.interactive_menu(io.StringIO("5\nb\n1\n\n\n\n\n\n"),network(v6="missing"))
        self.assertEqual(a.family,4)
        self.assertEqual(len(mts.select_servers(a)),1)
        self.assertIn("НЕТ МАРШРУТА",capture.getvalue())
    def test_auto_families(self):
        for v4,v6,expected in [("ready","missing",4),("missing","ready",6),("ready","ready",0),("ready","unknown",0),("missing","missing",0)]:
            self.assertEqual(mts.auto_family(network(v4,v6)),expected)
        self.assertEqual(mts.parse_args(["--both"]).family,0)
        self.assertIsNone(mts.parse_args(["--auto"]).family)
    def test_route_detection(self):
        interfaces=[{"ifname":"eth0","addr_info":[{"scope":"global","local":"192.0.2.10","prefixlen":24},
             {"scope":"link","local":"fe80::1","prefixlen":64},{"scope":"global","local":"2001:db8::2","tentative":True}]}]
        def ip_output(cmd,timeout):
            if "address" in cmd:
                return types.SimpleNamespace(stdout=json.dumps(interfaces),returncode=0)
            if "-4" in cmd:
                return types.SimpleNamespace(stdout=json.dumps([{"prefsrc":"192.0.2.10","dev":"eth0"}]),returncode=0)
            return types.SimpleNamespace(stdout="",returncode=1)
        with patch.object(mts.shutil,"which",return_value="/mock/ip"),patch.object(mts,"output_of",side_effect=ip_output),patch.object(mts.socket,"socket",side_effect=OSError(errno.ENETUNREACH,"mock")):
            info=mts.route_info()
        self.assertEqual(info[4]["source"],"192.0.2.10")
        self.assertEqual(info[4]["dev"],"eth0")
        self.assertEqual(info[6]["addresses"],[])
        self.assertEqual(info[6]["state"],"missing")
    def test_route_fallback(self):
        with patch.object(mts.shutil,"which",return_value=None),patch.object(mts.socket,"socket",side_effect=OSError(errno.EACCES,"mock")):
            self.assertEqual(mts.auto_family(mts.route_info()),0)
    def test_estimate(self):
        a=mts.parse_args(["--quick","--both"])
        plan=mts.plan_tasks(mts.SERVERS[:1],a)
        self.assertEqual(mts.traffic_estimate(plan,a),2.5e9)
        opts=mts.profile_options(["--all"],["--both"])
        self.assertIn("390 зам.",opts[3][1])
        self.assertIn("65 мин",opts[3][1])
    def test_missing_iperf_menu_defaults_to_check(self):
        with contextlib.redirect_stdout(io.StringIO()) as capture:
            a=mts.interactive_menu(io.StringIO("\n"*5),network(),client_available=False)
        self.assertTrue(a.precheck)
        self.assertIn("не установлен",capture.getvalue())
    def test_default_russian_and_explicit_locale(self):
        for args,expected in [([], "Город"), (["--lang","auto"], "City"), (["--lang","en"], "City")]:
            with patch.dict(os.environ, {"LC_ALL":"C","LANG":"C"}):
                with contextlib.redirect_stdout(io.StringIO()) as capture:
                    self.assertEqual(mts.main(["--list",*args]),0)
                self.assertIn(expected,capture.getvalue())
    def test_color_override(self):
        with contextlib.redirect_stdout(io.StringIO()) as capture, patch.dict(os.environ,{"NO_COLOR":"1","TERM":"dumb"}):
            self.assertEqual(mts.main(["--list","--color","always"]),0)
        self.assertIn("\x1b[",capture.getvalue())
        with contextlib.redirect_stdout(io.StringIO()) as capture:
            self.assertEqual(mts.main(["--list","--no-color"]),0)
        self.assertNotIn("\x1b[",capture.getvalue())
    @unittest.skipUnless(os.name=="posix", "requires POSIX terminal")
    def test_piped_menu_pty(self):
        import fcntl
        import pty
        import select
        import signal
        import struct
        import termios
        import time
        with tempfile.TemporaryDirectory() as d:
            fake=Path(d)/"iperf3"
            fake.write_text("#!/bin/sh\nexit 0\n")
            fake.chmod(0o700)
            pid,fd=pty.fork()
            if pid==0:
                os.environ["TERM"]="xterm-256color"
                os.environ["LANG"]="ru_RU.UTF-8"
                os.environ.pop("LC_ALL",None)
                os.environ.pop("LC_MESSAGES",None)
                os.environ.pop("NO_COLOR",None)
                os.environ["PATH"]=d+os.pathsep+os.environ.get("PATH","")
                fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack("HHHH",45,112,0,0))
                os.execlp("bash","bash","-c",'cat "$1" | bash; rc=$?; echo __RESTORED__; stty -a; exit "$rc"',"bash",str(SCRIPT))
            def read_until(needle,limit=5):
                deadline=time.monotonic()+limit
                output=b""
                while time.monotonic()<deadline:
                    if select.select([fd],[],[],0.1)[0]:
                        try:
                            output+=os.read(fd,65536)
                        except OSError:
                            break
                        if needle.encode() in output:
                            return output
                self.fail("Не появился ожидаемый этап: "+needle)
            reaped=False
            try:
                output=read_until("↑/↓ или цифра")
                self.assertIn(b"\x1b[1;36m",output)
                os.write(fd,b"\x1b[B\r")
                read_until("02 / СЕМЕЙСТВО IP")
                os.write(fd,b"b")
                read_until("01 / ГЕОГРАФИЯ")
                os.write(fd,b"1\r")
                read_until("02 / СЕМЕЙСТВО IP")
                os.write(fd,b"\r")
                read_until("03 / УРОВЕНЬ ТЕСТИРОВАНИЯ")
                os.write(fd,b"\r")
                read_until("04 / НАСТРОЙКИ НАГРУЗКИ")
                os.write(fd,b"\r")
                read_until("ДИАГНОСТИКА И ОТЧЁТ")
                os.write(fd,b"\r")
                read_until("05 / ГОТОВО К ЗАПУСКУ")
                os.write(fd,b"q")
                tail=read_until("__RESTORED__")
                deadline=time.monotonic()+5
                while time.monotonic()<deadline:
                    if select.select([fd],[],[],0.1)[0]:
                        try:
                            tail+=os.read(fd,65536)
                        except OSError:
                            break
                _,status=os.waitpid(pid,0)
                reaped=True
                self.assertEqual(os.waitstatus_to_exitcode(status),130)
                stty=tail.decode(errors="replace").split("__RESTORED__",1)[-1]
                self.assertRegex(stty,r"(?<!-)\bicanon\b")
                self.assertRegex(stty,r"(?<!-)\becho\b")
            finally:
                if not reaped:
                    try:
                        os.kill(pid,signal.SIGKILL)
                        os.waitpid(pid,0)
                    except OSError:
                        pass
                os.close(fd)
    @unittest.skipIf(os.name == "nt", "POSIX bash/pipe selectors required")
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
            self.assertEqual(mts.main(["--quick","--server","msk","--server","spb","-4","--no-save"]),0)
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
                self.assertEqual(mts.main(["-4","--out",d,"--lang","ru","--share"]),0)
            folder=next(Path(d).iterdir())
            self.assertTrue(folder.name.startswith("iperf-mts-"))
            with (folder/"summary.csv").open(encoding="utf-8") as file:
                results=list(csv.DictReader(file))
            self.assertEqual(len(results),3)
            self.assertEqual(results[0]["upload_mbps"],"90.0")
            self.assertTrue((folder/"summary.json").exists())
            self.assertTrue((folder/"share.md").exists())
            self.assertIn("MTS iPerf", (folder/"share.md").read_text(encoding="utf-8"))
            self.assertIn("СОХРАНЕНО В BENCH",capture.getvalue())
            self.assertIn("Адрес / DNS",capture.getvalue())
            self.assertNotIn("ИТОГОВАЯ СВОДКА",capture.getvalue())
            self.assertEqual(capture.getvalue().count("Адрес / DNS"),1)
            self.assertGreaterEqual(capture.getvalue().count("TCP P4"),2)
            self.assertEqual(results[0]["icmp_rtt_ms"],"2")
            self.assertEqual(results[0]["icmp_loss_percent"],"0")
            self.assertNotIn("\033",capture.getvalue())
    def test_dns_failure(self):
        with contextlib.redirect_stdout(io.StringIO()), patch.object(mts.shutil,"which",return_value="/mock/iperf3"), patch.object(mts,"resolve",return_value=("NO_DNS",[])):
            self.assertEqual(mts.main(["-6","--no-save"]),1)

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
                self.assertEqual(mts.main(["--full","--both","--server","msk","--server","pk","--lang","ru","--no-save"]),0)
            lines=capture.getvalue().splitlines()
            too_long=[l for l in lines if mts.visible_width(l)>max(25,min(160,cols-1))]
            self.assertFalse(too_long,too_long)
            self.assertIn("Адрес / DNS",capture.getvalue())
            self.assertIn("100,0%",capture.getvalue())
            self.assertIn("2001:db8:ffff:ffff:ffff:ffff:ffff:ffff",capture.getvalue())


    def test_compact_pairs_and_duplex(self):
        a=mts.parse_args(["--standard","-4"])
        endpoint=dict(city="Москва",hostname="st.mtsws.net",ip_family=4,
                      addresses=["192.0.2.1"],icmp_rtt_ms=1.5,icmp_loss_percent=0,
                      geo_city="Example City",geo_country="ZZ",geo_asn=64500,
                      geo_org="Example Network",geo_source="fixture.mmdb",asn_source="fixture.mmdb")
        rows=[{**row("bidir"),"status":"OK","upload_mbps":101.2,"download_mbps":102.3,
               "upload_retransmits":123456,"download_retransmits":234567},
              {**row("upload"),"status":"OK","upload_mbps":103.4,"upload_retransmits":0},
              {**row("download"),"status":"BUSY"}]
        with contextlib.redirect_stdout(io.StringIO()) as capture, patch.object(mts,"WIDTH",112):
            mts.compact_report(rows,[endpoint],a)
        output=capture.getvalue()
        self.assertEqual(output.count("Адрес / DNS"),1)
        self.assertEqual(output.count("192.0.2.1"),1)
        for value in ("TCP P4 ↕","TCP P4 ↑↓","101,2","102,3","103,4","Занят","AS64500","Example","1,50/0,0%","fixture.mmdb"):
            self.assertIn(value,output)
        self.assertEqual(len(mts.group_results(rows)),2)

    def test_compact_failed_duplex_and_dns(self):
        r={**row("bidir"),"status":"NO_DNS","address":None}
        with contextlib.redirect_stdout(io.StringIO()) as capture:
            mts.compact_report([r],[],mts.parse_args(["--quick","-4"]))
        output=capture.getvalue()
        self.assertIn("st.mtsws.net",output)
        self.assertEqual(output.count("Нет DNS"),1)

    def test_compact_udp_metrics(self):
        rows=[{**row("upload","UDP"),"status":"OK","upload_mbps":100.0,"udp_rate":"100M",
               "udp_lost_percent":0.0,"udp_jitter_ms":0.12},
              {**row("download","UDP"),"status":"OK","download_mbps":99.2,"udp_rate":"100M",
               "udp_lost_percent":0.8,"udp_jitter_ms":0.34}]
        with contextlib.redirect_stdout(io.StringIO()) as capture, patch.object(mts,"WIDTH",112):
            mts.compact_report(rows,[],mts.parse_args(["--full","-4","--no-ping"]))
        output=capture.getvalue()
        for value in ("UDP 100M","100,0","99,2","0,00%/0,80%","0,12/0,34"):
            self.assertIn(value,output)
        self.assertNotIn("ICMP",output)

    def test_verbose_report(self):
        end={"sum_sent":summary(100e6,10),"sum_received":summary(90e6),
             "sum_sent_bidir_reverse":summary(90e6,12),"sum_received_bidir_reverse":summary(80e6)}
        def proc(cmd,timeout):
            return types.SimpleNamespace(stdout="iperf 3.test" if "--version" in cmd else data(end),stderr="",returncode=0)
        with contextlib.redirect_stdout(io.StringIO()) as capture, patch.object(mts.shutil,"which",return_value="/mock/iperf3"), patch.object(mts,"resolve",return_value=("OK",["192.0.2.1"])), patch.object(mts,"ping",return_value=(2,0)), patch.object(mts,"output_of",side_effect=proc):
            self.assertEqual(mts.main(["--quick","--verbose","-4","--lang","ru","--no-save"]),0)
        for value in ("ИЗМЕРЕНИЯ","СЕТЕВАЯ ДОСТУПНОСТЬ","ИТОГОВАЯ СВОДКА","Адрес / DNS"):
            self.assertIn(value,capture.getvalue())

    def test_compact_progress_single_line(self):
        with patch.object(mts,"LIVE",True),patch.object(mts,"WIDTH",60),contextlib.redirect_stdout(io.StringIO()) as capture:
            progress=mts.CompactProgress(3)
            progress.update(row(),1,"Тест 1",{"sum":summary(100e6)})
            progress.update(row(),2,"Ожидание 15 с")
            progress.done(row(),2)
            progress.finish()
        output=capture.getvalue()
        self.assertIn("1/3",output)
        self.assertIn("2/3",output)
        self.assertIn("Ожидание",output)
        self.assertNotIn("\n",output)
        self.assertTrue(output.endswith("\r"))

    def test_geo_local_cache_and_privacy(self):
        a=mts.parse_args([])
        def scalar(tool,path,address,*keys):
            return {("country","iso_code"):"ZZ",("city","names","ru"):"Example City",
                    ("autonomous_system_number",):64500,
                    ("autonomous_system_organization",):"Example Network"}.get(keys)
        with patch.object(mts,"geo_db_path",side_effect=lambda explicit,kind:Path(kind+".mmdb")),patch.object(mts.shutil,"which",return_value="/mock/mmdblookup"),patch.object(mts,"geo_scalar",side_effect=scalar) as lookup,patch.object(mts,"output_of") as remote:
            geo=mts.GeoLookup(a)
            self.assertEqual(geo.get("192.0.2.1"),{})
            self.assertEqual(geo.get("2001:db8::1"),{})
            self.assertEqual(geo.get("8.8.8.8")["geo_asn"],64500)
            self.assertEqual(geo.get("8.8.8.8")["geo_city"],"Example City")
            self.assertEqual(lookup.call_count,4)
            remote.assert_not_called()

    def test_geo_online_opt_in_matching_response(self):
        response=dict(ip="8.8.8.8",country_code="ZZ",city="Example City",asn="AS64500",org="Example Network")
        with patch.object(mts,"geo_db_path",return_value=None),patch.object(mts.shutil,"which",return_value="/mock/curl"),patch.object(mts,"output_of",return_value=types.SimpleNamespace(stdout=json.dumps(response),returncode=0)) as proc:
            self.assertEqual(mts.GeoLookup(mts.parse_args([])).get("8.8.8.8"),{})
            proc.assert_not_called()
            geo=mts.GeoLookup(mts.parse_args(["--geo-online"]))
            self.assertEqual(geo.get("8.8.8.8")["asn_source"],"ipapi.co")
            self.assertEqual(geo.get("8.8.8.8")["geo_asn"],64500)
            proc.assert_called_once()
            self.assertEqual(proc.call_args.args[0][-1],"https://ipapi.co/8.8.8.8/json/")
            bad=mts.GeoLookup(mts.parse_args(["--geo-online"]))
            self.assertEqual(bad.get("1.1.1.1"),{})
            self.assertTrue(bad.online_failed)

    def test_geo_scalar_and_validation(self):
        with patch.object(mts,"output_of",return_value=types.SimpleNamespace(stdout='  64500 <uint32>\n',returncode=0)):
            self.assertEqual(mts.geo_scalar("mmdblookup",Path("ASN.mmdb"),"8.8.8.8","autonomous_system_number"),64500)
        with patch.object(mts,"output_of",return_value=types.SimpleNamespace(stdout='  "Example City" <utf8_string>\n',returncode=0)):
            self.assertEqual(mts.geo_scalar("mmdblookup",Path("City.mmdb"),"8.8.8.8","city","names","en"),"Example City")
        self.assertIsNone(mts.geo_asn("AS0"))
        self.assertIsNone(mts.geo_asn("AS4294967296"))
        self.assertIsNone(mts.geo_country("unknown"))
        self.assertIsNone(mts.geo_text("=1+1"))
        self.assertNotIn("\x1b",mts.geo_text("City\x1b[31m"))

    def test_geo_export(self):
        rows=[{**row(),"status":"OK"}]
        endpoints=[{**row(),"icmp_loss_percent":0,"icmp_rtt_ms":1.5,
                    "geo_country":"ZZ","geo_city":"Example City","geo_asn":64500,
                    "geo_org":"Example Network","geo_source":"City.mmdb","asn_source":"ASN.mmdb"}]
        mts.enrich_rows(rows,endpoints)
        with tempfile.TemporaryDirectory() as d:
            mts.save(Path(d),rows,endpoints,1,mts.parse_args([]))
            with (Path(d)/"summary.csv").open(encoding="utf-8") as f:
                exported=next(csv.DictReader(f))
            self.assertEqual(exported["geo_asn"],"64500")
            self.assertEqual(exported["icmp_rtt_ms"],"1.5")
            self.assertEqual(json.loads((Path(d)/"summary.json").read_text(encoding="utf-8"))["results"][0]["geo_source"],"City.mmdb")

if __name__=="__main__":
    unittest.main()
