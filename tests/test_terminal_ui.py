import contextlib,importlib.util,io,pathlib,subprocess,sys,unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('terminal_ui',ROOT/'common/terminal_ui.py')
ui=importlib.util.module_from_spec(spec);spec.loader.exec_module(ui)
ui.tr=str;ui.COLOR=False;ui.WIDTH=80
class TerminalUITest(unittest.TestCase):
    def test_generated_sources_identical(self):
        subprocess.run([sys.executable,str(ROOT/'common/embed_terminal_ui.py'),'--check'],check=True)
    def test_adaptive_geometry_and_control_sanitization(self):
        for width in (25,40,79,112):
            t=ui.Table(['Сервис','IPv4','IPv6'],[29,25,25],[14,10,10],width=width)
            with contextlib.redirect_stdout(io.StringIO()) as out:
                t.start()
                t.row(['Тест 中文','\x1b[31m192.0.2.1','2001:db8:0:1:2:3:4:5'])
                t.finish()
            result=out.getvalue()
            self.assertNotIn('\x1b',result)
            self.assertTrue(all(ui.visible_width(line)<=width for line in result.splitlines()))
            self.assertIn('192.0.2.1',result.replace('\n','').replace(' ','').replace('│',''))
if __name__=='__main__':unittest.main()
