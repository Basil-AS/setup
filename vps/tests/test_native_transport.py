"""Integration against a local TLS server; no external data, no bypassed TLS."""
import gzip
import http.server
import importlib.util
import pathlib
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import unittest

spec=importlib.util.spec_from_file_location('native_probes',pathlib.Path(__file__).resolve().parents[1]/'src/service_probes.py')
p=importlib.util.module_from_spec(spec);sys.modules[spec.name]=p;spec.loader.exec_module(p)

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def do_GET(self):
        if self.path=='/redirect':
            self.send_response(302);self.send_header('Location','/region');self.end_headers();return
        body=gzip.compress(b'{"requestCountry":"DE"}')
        if self.path=='/large':body=gzip.compress(b'x'*12_100_000)
        self.send_response(200);self.send_header('Content-Encoding','gzip')
        self.send_header('Content-Length',str(len(body)));self.send_header('X-Client-Country','DE')
        self.end_headers();self.wfile.write(body)
    def do_POST(self):
        body=self.rfile.read(int(self.headers['Content-Length']))
        self.send_response(200);self.end_headers();self.wfile.write(body)

class V6Server(http.server.HTTPServer):
    address_family=socket.AF_INET6

class NativeTransport(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not shutil.which('openssl'):raise unittest.SkipTest('openssl missing')
        cls.temp=tempfile.TemporaryDirectory()
        folder=pathlib.Path(cls.temp.name)
        cls.cert=str(folder/'test-cert.pem');cls.key=str(folder/'test-key.pem')
        subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1',
                         '-subj','/CN=localhost','-addext','subjectAltName=IP:127.0.0.1,IP:::1',
                         '-keyout',cls.key,'-out',cls.cert],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        try: cls.http=p.NativeHTTP(cls.cert)
        except RuntimeError as err: raise unittest.SkipTest(str(err))
    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()
    def check_transport(self,family):
        addr='127.0.0.1' if family==4 else '::1'
        try: server=(http.server.HTTPServer if family==4 else V6Server)((addr,0),Handler)
        except OSError as err:
            if family==6:self.skipTest('IPv6 loopback unavailable: '+str(err))
            raise
        context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.load_cert_chain(self.cert,self.key)
        server.socket=context.wrap_socket(server.socket,server_side=True)
        worker=threading.Thread(target=server.serve_forever,daemon=True);worker.start()
        self.addCleanup(server.server_close);self.addCleanup(worker.join,2);self.addCleanup(server.shutdown)
        root='https://'+(addr if family==4 else '['+addr+']')+':'+str(server.server_port)
        probe=p.P('test','Test','local',root+'/redirect','response_region')
        args=self.http.request(probe,family,'','',3)
        self.assertEqual(args[0],200);self.assertEqual(args[1],'{"requestCountry":"DE"}')
        self.assertIsNone(args[3]);self.assertEqual(p.classify(probe,family,*args)['country'],'DE')
        post=p.P('test','Test','post',root+'/post','response_region',data='{"requestCountry":"JP"}')
        self.assertEqual(self.http.request(post,family,'','',3)[1],'{"requestCountry":"JP"}')
        large=p.P('test','Test','large',root+'/large')
        self.assertIsNotNone(self.http.request(large,family,'','',3)[3])
        # Without the temporary CA there must be a TLS validation error.
        self.assertIsNotNone(p.NativeHTTP().request(probe,family,'','',3)[3])
    def test_ipv4(self):self.check_transport(4)
    def test_ipv6(self):self.check_transport(6)

if __name__=='__main__':unittest.main()
