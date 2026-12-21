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
    def test_modern_key_value_and_long_ip(self):
        ip="2001:db8:ffff:ffff:ffff:ffff:ffff:ffff"
        for width in (39,47,63,79,112,159):
            table=ui.Table(["Параметр","Значение"],[30,48],[14,12],width=width,compact=True)
            with contextlib.redirect_stdout(io.StringIO()) as out:
                table.start()
                table.row([ip,"reachable"])
                table.row(["IPv6",ip])
                table.finish()
            result=out.getvalue()
            self.assertEqual(result.count(ip),2)
            self.assertNotIn("│",result)
            self.assertTrue(all(ui.visible_width(line)<=width for line in result.splitlines()))
    def test_compact_does_not_stretch_sparse_columns(self):
        t=ui.Table(['Сервис','IPv4'],[23,19],[14,10],width=159,compact=True)
        self.assertLess(t.total,60)
        result=t.render(['ChatGPT','✓ DE'])[0]
        self.assertLess(result.index('✓'),30)
    def test_record_field_full_width(self):
        ip="2001:db8:ffff:ffff:ffff:ffff:ffff:ffff"
        self.assertIn(ip,"\n".join(ui.record_field("Adr / DNS",ip,len(ip))))
    def test_ansi_flag_and_emoji_widths(self):
        ui.COLOR=True
        try:
            flag=ui.format_flag("DE")
            self.assertEqual(ui.visible_width(flag),2)
            styled=ui.paint(flag+" DE","1;32")
            self.assertEqual(ui.visible_width(styled),5)
            padded=ui.ansi_pad(styled,10)
            self.assertEqual(ui.visible_width(padded),10)
            bar=ui.progress_bar(7,10,10,color="36")
            self.assertEqual(ui.visible_width(bar),10)
        finally:
            ui.COLOR=False
    def test_cards_and_pairs_fit_all_widths(self):
        for width in (25,46,76,88,112):
            card=ui.render_card("Платформы",["Google       DE","YouTube      NL"],width=width,summary="DE 2/2")
            self.assertTrue(all(ui.visible_width(ln)<=width for ln in card),width)
            if width>=30:
                self.assertTrue(card[0].startswith("╭─") and card[0].endswith("╮"))
                self.assertTrue(card[-1].startswith("╰") and card[-1].endswith("╯"))
                self.assertTrue(all(ui.visible_width(ln)==width for ln in card))
            pair=ui.render_card_pair(
                ("Платформы",["Google  DE","Claude  DE"],"1;36",""),
                ("AI сервисы",["OpenAI  ✓","Anthropic  ✓"],"1;36",""),
                width=width,
            )
            self.assertTrue(all(ui.visible_width(ln)<=width for ln in pair),width)
            if width>=76:
                self.assertEqual(pair[0].count("╭─"),2)
                self.assertTrue(all(ui.visible_width(ln)==width for ln in pair))
            blk=ui.bar_block(["VPS Audit · IPRegion","DE  Германия"],width=width)
            self.assertTrue(all(ui.visible_width(ln)<=width for ln in blk),width)
if __name__=='__main__':unittest.main()
