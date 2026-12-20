import importlib.util
import pathlib
import sys
import unittest
from unittest.mock import patch
spec=importlib.util.spec_from_file_location('probes',pathlib.Path(__file__).resolve().parents[1]/'src/service_probes.py')
p=importlib.util.module_from_spec(spec);sys.modules[spec.name]=p;spec.loader.exec_module(p)

def probe(service,method):
    return next(x for x in p.CATALOG if (x.service,x.method)==(service,method))

class TestProbes(unittest.TestCase):
    def result(self,s,m,body,code=200,**opts):
        return p.classify(probe(s,m),4,code,body,'',**opts)
    def test_accounts_and_iso(self):
        r=self.result('google','accounts_region',"<input value='DE' name='region'>")
        self.assertEqual(r['country'],'DE')
        self.assertEqual(self.result('gemini','html_alpha3',',2,1,200,"DEU"')['country'],'DE')
        self.assertIsNone(self.result('gemini','html_alpha3',',2,1,200,"ZZZ"')['country'])
        self.assertIsNone(self.result('google','accounts_region',"<input name='region' value='DE'><input name='region' value='FR'>")['country'])
    def test_gemini_rpc(self):
        import json
        body=")]}'\n"+json.dumps([['wrb.fr','K4WWud',json.dumps([['Berlin, Germany']])]])
        r=self.result('gemini','rpc_location',body)
        self.assertEqual((r['city'],r['country']),('Berlin','DE'))
    def test_youtube_fallback(self):
        r=self.result('youtube','sw_data',")]}'\n[[null,null,[[[null,\"GB\"]]]]]")
        self.assertEqual(r['country'],'GB')
        self.assertEqual(self.result('youtube','html_region','"INNERTUBE_CONTEXT_GL":"JP"')['country'],'JP')
    def test_country_unknown(self):
        for status in (403,429,500,401):
            self.assertIsNone(self.result('google','accounts_region',"<input name='region' value='DE'>",status)['country'])
        self.assertIsNone(self.result('google','accounts_region',"<input name='region' value='DE'> cf_chl_opt")['country'])
        self.assertIsNone(self.result('google','accounts_region','locale en-US')['country'])
        self.assertIsNone(self.result('google','accounts_region','',error='timeout')['country'])
    def test_availability(self):
        r=self.result('openai_api','api_http','{}',401)
        self.assertEqual(r['status'],'auth_required');self.assertIsNone(r['country'])
        self.assertEqual(self.result('openai_api','api_http','unsupported_country_region_territory',403)['status'],'region_rejected')
        self.assertEqual(self.result('openai_api','api_http','cf_chl_opt unsupported_country_region_territory',403)['status'],'unknown')
        self.assertEqual(self.result('youtube_premium','landing','not available in your country')['status'],'region_rejected')
    def test_cdn_scope(self):
        r=self.result('youtube_cdn','mapping','example => fra07s01')
        self.assertEqual(r['node'],'fra07s01');self.assertIsNone(r['country'])
        self.assertEqual(r['signal_scope'],'edge')
    def test_family_and_catalog(self):
        data=[]
        p.run(1,[4,6],'','',3,{},data.append,fixture={'google/accounts_region/4':{'code':200,'body':'<input name="region" value="DE">'}})
        self.assertEqual(len(data),2*sum((2 if x.kind=="availability" else 1) for x in p.CATALOG if x.level==1))
        self.assertEqual(next(r for r in data if r['service']=='google' and r['ip_version']==4)['country'],'DE')
        self.assertIsNone(next(r for r in data if r['service']=='google' and r['ip_version']==6)['country'])
        self.assertTrue(all(r['transport']=='fixture' for r in data))
        self.assertFalse(self.result('google','accounts_region','',proxy=True)['family_verified'])
    def test_every_service_has_region_observation(self):
        rows=[]
        p.run(3,[4,6],'','',3,{},rows.append,fixture={})
        for family in (4,6):
            regions={r['service'] for r in rows if r['ip_version']==family and r['kind']=='service_region'}
            expected={x.service for x in p.CATALOG if x.kind in ('service_region','availability')}
            self.assertEqual(regions,expected)
        self.assertTrue(all(r['country'] is None for r in rows))
    def test_response_region_independent(self):
        x=probe('openai_api','api_http')
        r,geo=p.execute(x,4,None,fixture={'openai_api/api_http':{'code':200,'body':'{"requestCountry":"DE"}'}})
        self.assertEqual(r['status'],'http_reachable')
        self.assertEqual(geo['country'],'DE')
        self.assertEqual(geo['kind'],'service_region')
        for fixture in (
            {'code':200,'body':'{"countries":["DE","FR"],"locale":"en-US","country":"US"}'},
            {'code':403,'body':'{"requestCountry":"DE"}'},
            {'code':200,'body':'{"requestCountry":"DE","ipCountry":"FR"}'},
            {'code':200,'body':'{"requestCountry":"DE"}','effective_url':'https://example.com/'},
        ):
            _,region=p.execute(x,4,None,fixture={'openai_api/api_http':fixture})
            self.assertIsNone(region['country'])
    def test_provider_specific(self):
        for service,method,body,expected in (
            ('dazn','startup','{"Region":{"GeolocatedCountry":"DE"}}','DE'),
            ('abema','ip_check','{"isoCountryCode":"JP"}','JP'),
            ('bilibili','zone','{"data":{"country_code":886}}','TW'),
            ('fubo','location','{"country_code2":"CA"}','CA'),
            ('nhk','geoip','{"country_code":"JP"}','JP'),
            ('francetv','edge_geo','{"reponse":{"geo_info":{"country_code":"FR"}}}','FR'),
        ):
            self.assertEqual(self.result(service,method,body)['country'],expected)
        self.assertEqual(p.classify(probe('iqiyi','client_header'),4,200,'','x-custom-client-ip: 192.0.2.1:SG\r\n')['country'],'SG')
        self.assertEqual(p.classify(probe('hotstar','geo_cookie'),4,200,'','set-cookie: geo=IN; Secure\r\n')['country'],'IN')
    def test_reference_requests(self):
        for service,method,header,path,body in (
            ('claude','bootstrap','User-Agent: Claude','statsig.user.country','{"statsig":{"user":{"country":"DE"}}}'),
            ('chatgpt','bootstrap_region','Statsig-Api-Key: client-','derived_fields.country','{"derived_fields":{"country":"DE"}}'),
            ('twitch','graphql_region','Client-Id: ','0.data.requestInfo.countryCode','[{"data":{"requestInfo":{"countryCode":"DE"}}}]'),
        ):
            q=probe(service,method)
            self.assertTrue(any(x.startswith(header) for x in q.headers))
            self.assertEqual(q.path,path)
            self.assertEqual(self.result(service,method,body)['country'],'DE')
        self.assertIn('token=',probe('netflix','client_location').url)
        self.assertEqual(probe('gemini','rpc_location').data,
            r'f.req=[[["K4WWud","[[0],[\"en-US\"]]",null,"generic"]]]')
        r=self.result('gemini','html_alpha3',',2,1,200,"DEU" <script src="g-recaptcha.js"></script>')
        self.assertEqual(r['country'],'DE')
    def test_ipv6_source_binding(self):
        class FakeHTTP:
            def request(self,q,family,bind,proxy,timeout):
                if q.service=='google':
                    return 200,'<input name="region" value="DE">','','',1,q.url
                return None,'','','network_error',1,q.url
        with patch.object(p,'NativeHTTP',return_value=FakeHTTP()):
            out=[]
            p.run(1,[4,6],'','',3,{},out.append,bind6='2001:db8::2')
        self.assertTrue(all(r['source_bind']=='2001:db8::2' for r in out if r['ip_version']==6))
        self.assertTrue(all(r['source_bind'] is None for r in out if r['ip_version']==4))
        with patch.object(p,'NativeHTTP',return_value=FakeHTTP()):
            out=[]
            p.run(1,[6],'eth-test','',3,{},out.append,bind6='2001:db8::2')
        self.assertTrue(all(r['source_bind']=='eth-test' for r in out))
    def test_native_error(self):
        # No external traffic: the reserved local port is deliberately not in use.
        try: http=p.NativeHTTP()
        except (RuntimeError,OSError): self.skipTest('libcurl unavailable')
        x=p.P('test','test','local','https://127.0.0.1:1/')
        code,body,headers,error,ms,url=http.request(x,4,'','',1)
        self.assertIsNone(code);self.assertTrue(error);self.assertLess(ms,2000)

if __name__=='__main__': unittest.main()
