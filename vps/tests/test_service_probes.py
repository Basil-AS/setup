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
    def test_provider_traits_without_country_or_score(self):
        import json
        probe=p.P('ipapi_is','ipapi.is','explicit_ip','https://api.ipapi.is/?q=192.0.2.1','json','geoip',path='location.country_code')
        r=p.classify(probe,4,200,json.dumps({'is_vpn':True,'is_proxy':False,'is_tor':'false'}),'')
        self.assertIsNone(r['country'])
        self.assertEqual(r['ip_traits'],{'vpn':True,'proxy':False})
        r=p.classify(probe,4,403,'{"is_vpn": true}','')
        self.assertNotIn('ip_traits',r)

    def test_terms_nested_html(self):
        probe=next(x for x in p.CATALOG if x.parser=='terms')
        r=p.classify(probe,6,200,'<span>Country version: </span><b>Germany</b>','')
        self.assertEqual(r['country'],'DE')
        r=p.classify(probe,4,200,'Country version: Germany Country version: France','')
        self.assertIsNone(r['country'])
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
    def test_edge_scope_and_strict_trace(self):
        q=probe('netflix','host_edge_trace')
        body='ip=192.0.2.1\nloc=DE\ncolo=FRA\n'
        r=p.classify(q,4,200,body,'',effective=q.url)
        self.assertEqual(r['country'],'DE')
        self.assertEqual(r['kind'],'service_edge_geo')
        self.assertIsNone(p.classify(q,4,200,'loc=DE','',effective=q.url)['country'])
        self.assertIsNone(p.classify(q,4,200,body,'',effective='https://example.com/cdn-cgi/trace')['country'])
        self.assertIsNone(p.classify(q,6,200,body,'',effective=q.url)['country'])
    def test_storefront_and_xml(self):
        q=probe('disney','market_redirect')
        r=p.classify(q,4,200,'','',effective='https://www.disneyplus.com/en-de')
        self.assertEqual(r['country'],'DE')
        self.assertEqual(r['kind'],'storefront_region')
        self.assertIsNone(p.classify(q,4,200,'','',effective=q.url)['country'])
        self.assertEqual(self.result('ookla','client_config_xml','<settings><client country="DE"/></settings>')['country'],'DE')
    def test_edge_fallback_only_for_missing_country(self):
        rows=[]
        f={'netflix/title_region':{'code':200,'body':'{}'},
           'netflix/host_edge_trace':{'code':200,'body':'ip=192.0.2.1\nloc=DE\ncolo=FRA\n'}}
        p.run(2,[4],'','',3,{},rows.append,fixture=f)
        row=next(r for r in rows if r['service']=='netflix' and r['method']=='host_edge_trace')
        self.assertEqual(row['country'],'DE')
        self.assertTrue(all(r['country'] is None for r in rows if r['service']=='netflix' and r['kind']=='service_region'))

    def test_ai_reputation_exact_observed_address(self):
        rows=[]
        f={'claude/edge_client_location':{'code':200,'body':'ip=8.8.8.8\nloc=DE\ncolo=FRA\n'},
           'chatgpt/edge_client_location':{'code':200,'body':'ip=8.8.8.8\nloc=DE\ncolo=FRA\n'},
           'netcoffee/explicit_ip':{'code':200,'body':'{"trustScore":72,"ip":"8.8.8.8","type":"hosting"}'}}
        p.run(2,[4],'','',3,{},rows.append,fixture=f)
        risk=[r for r in rows if r['kind']=='ip_reputation']
        self.assertEqual(len(risk),1)
        self.assertEqual(risk[0]['ai_services'],['ChatGPT','Claude'])
        self.assertEqual(risk[0]['queried_ip'],'8.8.8.8')
        self.assertEqual(risk[0]['reputation_score'],72)
        self.assertIsNone(risk[0]['country'])
        self.assertEqual(risk[0]['score_direction'],'higher_trust')
        f['netcoffee/explicit_ip']['body']='{"trustScore":99,"ip":"1.1.1.1"}'
        f['ipquery/explicit_ip']={'code':200,'body':'{"ip":"8.8.8.8","risk":{"risk_score":21}}'}
        rows=[]
        p.run(2,[4],'','',3,{},rows.append,fixture=f)
        risk=[r for r in rows if r['kind']=='ip_reputation']
        self.assertEqual(len(risk),3)
        self.assertEqual(risk[0]['error'],'provider_ip_mismatch')
        self.assertEqual(risk[-1]['score_direction'],'higher_risk')
        self.assertEqual(risk[-1]['reputation_score'],21)
        self.assertEqual(risk[-1]['trust_score'],79)
        f['ipnet/explicit_ip']={'code':200,'body':'{"ip":"8.8.8.8","score":83,"data_complete":false}'}
        rows=[]
        p.run(2,[4],'','',3,{},rows.append,fixture=f)
        risk=[r for r in rows if r['kind']=='ip_reputation']
        self.assertEqual(len(risk),2)
        self.assertEqual(risk[-1]['trust_score'],83)
        self.assertFalse(risk[-1]['reputation_complete'])
    def test_notebooklm_redirect(self):
        q=probe('notebooklm','web')
        r=p.classify(q,4,200,'','',effective='https://notebooklm.google.com/?location=unsupported')
        self.assertEqual(r['status'],'region_rejected')
        self.assertIsNone(r['country'])
        r=p.classify(q,4,200,'','',effective='https://accounts.google.com/v3/signin/identifier')
        self.assertEqual(r['status'],'auth_required')
    def test_hbo_country_cookie(self):
        q=probe('max','country_cookie')
        r=p.classify(q,4,302,'','Set-Cookie: countryCode=DE; Secure',effective=q.url)
        self.assertEqual(r['country'],'DE')
        self.assertIsNone(p.classify(q,4,302,'','Set-Cookie: language=DE; Secure',effective=q.url)['country'])
    def test_country_context_no_cross_origin(self):
        q=probe('aistudio','request_context')
        self.assertEqual(p.classify(q,4,200,'{"requestCountry":"DE"}','',effective=q.url)['country'],'DE')
        self.assertIsNone(p.classify(q,4,200,'{"requestCountry":"DE"}','',effective='https://accounts.google.com/')['country'])

    def test_native_error(self):
        # No external traffic: the reserved local port is deliberately not in use.
        try: http=p.NativeHTTP()
        except (RuntimeError,OSError): self.skipTest('libcurl unavailable')
        x=p.P('test','test','local','https://127.0.0.1:1/')
        code,body,headers,error,ms,url=http.request(x,4,'','',1)
        self.assertIsNone(code);self.assertTrue(error);self.assertLess(ms,2000)

if __name__=='__main__': unittest.main()
