import importlib.util
import pathlib
import subprocess
import unittest
from unittest.mock import patch
spec=importlib.util.spec_from_file_location('speedtest_probe',pathlib.Path(__file__).resolve().parents[1]/'src/speedtest_probe.py')
p=importlib.util.module_from_spec(spec);spec.loader.exec_module(p)

class SpeedtestTests(unittest.TestCase):
    def test_units_and_missing(self):
        raw='{"server":{"id":1907,"name":"Example","location":"Example","country":"Example"},"interface":{"externalIp":"192.0.2.1"},"download":{"bandwidth":12500000},"upload":{"bandwidth":6250000},"ping":{"latency":10,"jitter":1}}'
        result=p.parse_result(raw,1907,4)
        self.assertEqual((result['download_mbps'],result['upload_mbps']), (100,50))
        self.assertIsNone(result['packet_loss_pct'])
        with self.assertRaises(ValueError): p.parse_result(raw,1907,6)
        with self.assertRaises(ValueError): p.parse_result(raw,1908,4)
    def test_never_accept_consent(self):
        def fake(args,timeout):
            if '--version' in args: return subprocess.CompletedProcess(args,0,'Speedtest by Ookla','')
            self.assertFalse(any('accept' in a for a in args))
            self.assertIn('--ip=192.0.2.1',args)
            return subprocess.CompletedProcess(args,1,'','License required')
        with patch.object(p,'call',side_effect=fake),patch.object(p.shutil,'which',return_value='/usr/bin/speedtest'),patch.object(p,'source_address',return_value='192.0.2.1'):
            rows=list(p.run('ru',[4]))
        self.assertEqual(len(rows),1)
        self.assertEqual(rows[0]['error'],'license_or_consent_required')
    def test_custom_routing(self):
        self.assertEqual(list(p.run('ru',[4],proxy='socks5h://example.invalid:1080'))[0]['status'],'skipped')
    def test_no_cli(self):
        with patch.object(p.shutil,'which',return_value=None):
            self.assertEqual(list(p.run('world',[6]))[0]['error'],'ookla_cli_required')
