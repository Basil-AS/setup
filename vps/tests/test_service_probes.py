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

    def test_2026_probes_and_parsers(self):
        import json
        # Disney+ Bamgrid GraphQL
        q_reg=probe('disney','bamgrid_region')
        r_reg=p.classify(q_reg,4,200,json.dumps({'extensions':{'sdk':{'session':{'location':{'countryCode':'DE'}}}}}),'')
        self.assertEqual(r_reg['country'],'DE')
        q_acc=probe('disney','bamgrid_access')
        r_acc=p.classify(q_acc,4,200,json.dumps({'extensions':{'sdk':{'session':{'inSupportedLocation':True,'location':{'countryCode':'DE'}}}}}),'')
        self.assertEqual(r_acc['status'],'http_reachable')
        self.assertTrue(r_acc['feature_verified'])
        r_acc_no=p.classify(q_acc,4,200,json.dumps({'extensions':{'sdk':{'session':{'inSupportedLocation':False}}}}),'')
        self.assertEqual(r_acc_no['status'],'region_rejected')

        # YouTube Premium Browse
        q_yt=probe('youtube_premium','innertube_browse')
        r_yt=p.classify(q_yt,4,200,'{"header":{"premiumPurchaseButtonRenderer":{}}}','')
        self.assertEqual(r_yt['status'],'http_reachable')
        self.assertTrue(r_yt['feature_verified'])
        self.assertEqual(p.classify(q_yt,4,200,'YouTube Premium is not available in your country','')['status'],'region_rejected')

        # Spotify Signup
        q_sp=probe('spotify_signup','signup_access')
        r_sp=p.classify(q_sp,4,200,'{"status":1,"is_country_launched":true,"country":"DE"}','')
        self.assertEqual(r_sp['status'],'http_reachable')
        self.assertTrue(r_sp['feature_verified'])
        self.assertEqual(p.classify(q_sp,4,200,'{"status":320,"is_country_launched":false}','')['status'],'region_rejected')

        # Google ZZ Unknown Region
        r_zz=self.result('google','accounts_region',"<input name='region' value='ZZ'>")
        self.assertIsNone(r_zz['country'])
        self.assertEqual(r_zz.get('unrecognized_region'),'ZZ')
        self.assertEqual(r_zz['error'],'google_unknown_region_zz')

        # Reddit ip_blocked vs Anthropic region_rejected
        r_red=self.result('reddit_guest','landing','Blocked by network security',403)
        self.assertEqual(r_red['status'],'ip_blocked')
        r_ant=self.result('anthropic_api','api_http','{"error":{"message":"Request not allowed"}}',403)
        self.assertEqual(r_ant['status'],'region_rejected')

        # Bilibili global Chinese names and calling codes
        q_bili=probe('bilibili','zone')
        self.assertEqual(p.classify(q_bili,4,200,'{"code":0,"data":{"country":"荷兰"}}','')['country'],'NL')
        self.assertEqual(p.classify(q_bili,4,200,'{"code":0,"data":{"country":"","country_code":49}}','')['country'],'DE')

        # Cloudflare & Netflix CDN edge_country / iata / node (country stays None)
        q_cf=probe('cloudflare_cdn','speed_meta')
        r_cf=p.classify(q_cf,4,200,'{"colo":{"iata":"FRA","cca2":"DE"}}','')
        self.assertIsNone(r_cf['country'])
        self.assertEqual(r_cf['edge_country'],'DE')
        self.assertEqual(r_cf['iata'],'FRA')
        self.assertEqual(r_cf['node'],'FRA')
        q_nf=probe('netflix_cdn','fast_targets')
        r_nf=p.classify(q_nf,4,200,'{"targets":[{"location":{"city":"Frankfurt","country":"DE"},"url":"https://ipv4-c001-fra001-ix.1.oca.nflxvideo.net/"}]}','')
        self.assertIsNone(r_nf['country'])
        self.assertEqual(r_nf['edge_country'],'DE')
        self.assertEqual(r_nf['iata'],'FRA')

        # ipapi.is "The Netherlands" and Net.Coffee snake_case trust_score
        q_ipapi=p.P('ipapi_is','ipapi.is','explicit_ip','https://api.ipapi.is/?q=203.0.113.1','json','geoip',path='location.country_code')
        r_nl=p.classify(q_ipapi,4,200,'{"country":"The Netherlands","location":{"city":"Amsterdam"}}','')
        self.assertEqual(r_nl['country'],'NL')
        q_nc=p.P('netcoffee','Net.Coffee','explicit_ip','https://ip.net.coffee/api/iprisk/203.0.113.1','json','ip_reputation')
        r_nc=p.classify(q_nc,4,200,'{"ip":"203.0.113.1","trust_score":84,"company_type":"hosting"}','')
        self.assertEqual(r_nc['trust_score'],84)
        self.assertEqual(r_nc['reputation_type'],'hosting')

        # RIPEstat RIR
        q_ripe=p.P('ripe','RIPEstat','explicit_ip','https://stat.ripe.net/data/rir-stats-country/data.json?resource=203.0.113.1','json','registry',path='data.located_resources.0.location')
        r_ripe=p.classify(q_ripe,4,200,'{"data":{"located_resources":[{"location":"NL"}]}}','')
        self.assertEqual(r_ripe['country'],'NL')

        # Enhanced HTML/Header/API probes (Google SERP, Gemini raw_marker/empty, Disney physical-location,
        # ChatGPT HTML, Instagram Polaris, Apple TV cookie, Grok x-country-code, Discovery+, Catchplay 400, Gemini API 403)
        q_serp=probe('google_search','serp_ip_location')
        r_serp=p.classify(q_serp,4,200,'<span>Berlin, Germany</span> - <a>From your internet address</a>','')
        self.assertEqual((r_serp['country'],r_serp['city']),('DE','Berlin'))
        self.assertEqual(p.classify(q_serp,4,200,'<html>enablejs</html>','')['error'],'js_required')
        r_gem_a3=self.result('gemini','html_alpha3',',2,1,200,"DEU"')
        self.assertEqual((r_gem_a3['country'],r_gem_a3.get('raw_marker')),('DE','DEU'))
        self.assertEqual(self.result('gemini','rpc_location',')]}\'\n[["wrb.fr","K4WWud","[[]]"]]')['error'],'google_empty_location')
        self.assertEqual(p.classify(probe('disney','physical_location_hdr'),4,200,'','physical-location: NL\r\n')['country'],'NL')
        self.assertEqual(p.classify(probe('chatgpt','html_ssr_country'),4,200,'{"ip":"203.0.113.1","country":"NL"}','')['country'],'NL')
        self.assertEqual(p.classify(probe('instagram','polaris_country'),4,200,'["PolarisSiteData",[],{"country_code":"NL"}]','')['country'],'NL')
        self.assertEqual(p.classify(probe('apple_tv','geo_cookie'),4,200,'','set-cookie: geo=NL; path=/\r\n')['country'],'NL')
        self.assertEqual(p.classify(probe('grok','web_region'),4,200,'','x-country-code: NL\r\n')['country'],'NL')
        self.assertEqual(p.classify(probe('catchplay','geo'),4,400,'{"code":"100016","message":"The location NL is not allowed."}','')['country'],'NL')
        self.assertEqual(p.classify(probe('gemini_api','api_http'),4,403,'{"error":{"message":"Permission denied on the service."}}','')['status'],'auth_required')

        # Google Search 2026 contentinfo / O3yKUb / utm_source=google-ZZ
        q_gfoot=probe('google_search','homepage_footer')
        r_gf_de=p.classify(q_gfoot,4,200,'<div class="Ij8KCd" role="contentinfo"><style>.O3yKUb{}</style><div class="O3yKUb">Germany</div></div>','')
        self.assertEqual(r_gf_de['country'],'DE')
        r_gf_zz=p.classify(q_gfoot,4,200,'<div role="contentinfo"><a href="https://about.google/?utm_source=google-ZZ&fg=1">About</a></div>','')
        self.assertIsNone(r_gf_zz['country'])
        self.assertEqual(r_gf_zz.get('unrecognized_region'),'ZZ')

        # Google Maps APP_OPTIONS[8] without API key
        q_gmaps=probe('google_maps','app_options')
        r_gm_de=p.classify(q_gmaps,4,200,'window.APP_OPTIONS=[0,1,2,3,4,5,6,7,["en","de","Germany"]];window.APP_INITIALIZATION_STATE=[];','')
        self.assertEqual(r_gm_de['country'],'DE')
        r_gm_zz=p.classify(q_gmaps,4,200,'window.APP_OPTIONS=[0,1,2,3,4,5,6,7,["en",null,"Global"]];window.APP_INITIALIZATION_STATE=[];','')
        self.assertIsNone(r_gm_zz['country'])
        self.assertEqual(r_gm_zz.get('unrecognized_region'),'ZZ')

        # New AI native country markers, AWS WAF challenge header, 400 auth_required, and ARIN RDAP vCard
        self.assertEqual(p.classify(probe('copilot','user_region'),4,200,'{"regionCode":"DE"}','')['country'],'DE')
        self.assertEqual(p.classify(probe('cursor','country_cookie'),4,200,'','set-cookie: logoCountry=DE; Path=/\r\n')['country'],'DE')
        self.assertEqual(p.classify(probe('elevenlabs','country_cookie'),4,200,'','set-cookie: geo_country=DE; Path=/\r\n')['country'],'DE')
        self.assertEqual(p.classify(probe('midjourney','initial_geo'),4,200,'{"initialGeo":{"country":"DE","in_EU":true}}','')['country'],'DE')
        self.assertEqual(p.classify(probe('deepseek','landing'),4,202,'','x-amzn-waf-action: challenge\r\n')['error'],'challenge')
        self.assertEqual(p.classify(probe('github_copilot_api','api_http'),4,400,'bad request: missing required Authorization header','')['status'],'auth_required')
        q_rdap=p.P('rdap','RDAP','explicit_ip','https://rdap.org/ip/192.0.2.1','json','registry',path='country')
        r_rdap_arin=p.classify(q_rdap,4,200,'{"entities":[{"vcardArray":["vcard",[["adr",{"label":"1 Main St\\nBerlin\\nGermany"},"text",["","","","","","",""]]]]}]}','')
        self.assertEqual(r_rdap_arin['country'],'DE')

        # Google Maps Geolocation API (key must never leak into source/effective_url)
        class FakeMapsHTTP:
            def request(self, q, fam, bind, proxy, timeout):
                if 'geolocate' in q.url:
                    return 200, '{"location":{"lat":52.52,"lng":13.40},"accuracy":1200}', '', None, 10, q.url
                return 200, '{"results":[{"address_components":[{"long_name":"Berlin","short_name":"Berlin","types":["locality"]},{"long_name":"Germany","short_name":"DE","types":["country"]}]}]}', '', None, 10, q.url
        maps_recs=p._check_google_maps_geolocation(FakeMapsHTTP(),4,'','',5,'SECRET_TEST_KEY_123')
        self.assertEqual(len(maps_recs),1)
        self.assertEqual((maps_recs[0]['country'],maps_recs[0]['city'],maps_recs[0].get('accuracy_m')),('DE','Berlin',1200))
        self.assertNotIn('SECRET_TEST_KEY_123',json.dumps(maps_recs[0]))

    def test_region_dashboard_rendering(self):
        dash_spec=importlib.util.spec_from_file_location('region_dashboard',pathlib.Path(__file__).resolve().parents[1]/'src/region_dashboard.py')
        dash=importlib.util.module_from_spec(dash_spec);dash_spec.loader.exec_module(dash)
        records=[
            {'service':'ipify','label':'ipify','method':'observed_ip','kind':'egress','ip_version':4,'observed_ip':'203.0.113.42','status':'ip_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'google','label':'Google Accounts','method':'accounts_region','kind':'service_region','ip_version':4,'country':'DE','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'gemini','label':'Gemini','method':'rpc_location','kind':'service_region','ip_version':4,'country':'DE','city':'Berlin','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'youtube','label':'YouTube','method':'sw_data','kind':'service_region','ip_version':4,'country':'DE','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'openai_api','label':'OpenAI API','method':'api_http','kind':'availability','ip_version':4,'country':None,'status':'auth_required','http_status':401,'transport_family':4,'family_verified':True},
            {'service':'zdf','label':'ZDF','method':'landing','kind':'availability','ip_version':4,'country':None,'status':'http_reachable','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'ipinfo','label':'ipinfo.io','method':'explicit_ip','kind':'geoip','ip_version':4,'country':'DE','city':'Berlin','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'ripe','label':'RIPEstat','method':'explicit_ip','kind':'registry','ip_version':4,'country':'DE','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'cloudflare_cdn','label':'Cloudflare','method':'speed_meta','kind':'cdn','ip_version':4,'country':None,'edge_country':'DE','iata':'FRA','node':'FRA','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
        ]
        meta={'ipv4':'203.0.113.42','asn_4':'64496','org_4':'Example Hosting','rdap_country_4':'DE'}
        for lang in ('ru','en'):
            for width in (46,88):
                lines=dash.render_dashboard(records,width=width,color=False,lang=lang,mask_ip=True,requested_families=[4],host_meta=meta,ipregion_mode=True)
                joined='\n'.join(lines)
                self.assertIn('203.0.*.*',joined)
                self.assertNotIn('203.0.113.42',joined)
                self.assertIn('🇩🇪 DE',joined)
                self.assertIn('Berlin',joined)
                self.assertIn('ZDF',joined)
                self.assertIn('RIPEstat',joined)
                self.assertTrue(all(dash.visible_width(ln)<=width for ln in lines),[(dash.visible_width(x),x) for x in lines if dash.visible_width(x)>width])

        # Dual-stack wide cells must never collide at 79-80 cols, and Russian plural "4 сервиса" must be used.
        dual_records=[
            {'service':'ipify','label':'ipify','method':'observed_ip','kind':'egress','ip_version':4,'observed_ip':'192.0.2.10','status':'ip_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'ipify','label':'ipify','method':'observed_ip','kind':'egress','ip_version':6,'observed_ip':'2001:db8::10','status':'ip_observed','http_status':200,'transport_family':6,'family_verified':True},
            {'service':'gemini','label':'Gemini','method':'rpc_location','kind':'service_region','ip_version':4,'country':'DE','city':'Berlin','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'gemini','label':'Gemini','method':'rpc_location','kind':'service_region','ip_version':6,'country':'DE','city':'Berlin','status':'marker_observed','http_status':200,'transport_family':6,'family_verified':True},
            {'service':'youtube_premium','label':'YouTube Premium','method':'purchase_country','kind':'service_region','ip_version':4,'country':'JP','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'youtube_premium','label':'YouTube Premium','method':'innertube_browse','kind':'availability','ip_version':4,'country':None,'status':'region_rejected','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'youtube_premium','label':'YouTube Premium','method':'purchase_country','kind':'service_region','ip_version':6,'country':'JP','status':'marker_observed','http_status':200,'transport_family':6,'family_verified':True},
            {'service':'youtube_premium','label':'YouTube Premium','method':'innertube_browse','kind':'availability','ip_version':6,'country':None,'status':'region_rejected','http_status':200,'transport_family':6,'family_verified':True},
            {'service':'openai_api','label':'OpenAI API','method':'edge_client_location','kind':'service_edge_geo','ip_version':4,'country':'DE','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'openai_api','label':'OpenAI API','method':'api_http','kind':'availability','ip_version':4,'country':None,'status':'auth_required','http_status':401,'transport_family':4,'family_verified':True},
            {'service':'openai_api','label':'OpenAI API','method':'edge_client_location','kind':'service_edge_geo','ip_version':6,'country':'DE','status':'marker_observed','http_status':200,'transport_family':6,'family_verified':True},
            {'service':'openai_api','label':'OpenAI API','method':'api_http','kind':'availability','ip_version':6,'country':None,'status':'auth_required','http_status':401,'transport_family':6,'family_verified':True},
            {'service':'ipinfo','label':'ipinfo.io','method':'explicit_ip','kind':'geoip','ip_version':4,'country':'DE','city':'Berlin','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True},
            {'service':'ipinfo','label':'ipinfo.io','method':'explicit_ip','kind':'geoip','ip_version':6,'country':'DE','city':'Berlin','status':'marker_observed','http_status':200,'transport_family':6,'family_verified':True},
        ]
        for svc, lbl in (('max','HBO Max'),('apple','Apple'),('apple_tv','Apple TV'),('playstation','PlayStation')):
            dual_records.append({'service':svc,'label':lbl,'method':'m','kind':'service_region','ip_version':4,'country':'DE','status':'marker_observed','http_status':200,'transport_family':4,'family_verified':True})
            dual_records.append({'service':svc,'label':lbl,'method':'m','kind':'service_region','ip_version':6,'country':'AT','status':'marker_observed','http_status':200,'transport_family':6,'family_verified':True})
        dual_lines=dash.render_dashboard(dual_records,width=79,color=False,lang='ru',requested_families=[4,6])
        dual_text='\n'.join(dual_lines)
        self.assertTrue(all(dash.visible_width(ln)<=79 for ln in dual_lines))
        self.assertNotIn('Berlin🇩🇪',dual_text)
        self.assertNotIn('401○',dual_text)
        self.assertNotIn('регион🇯🇵',dual_text)
        self.assertIn('4 сервиса',dual_text)
        self.assertNotIn('4 сервисов',dual_text)

    def test_native_error(self):
        # No external traffic: the reserved local port is deliberately not in use.
        try: http=p.NativeHTTP()
        except (RuntimeError,OSError): self.skipTest('libcurl unavailable')
        x=p.P('test','test','local','https://127.0.0.1:1/')
        code,body,headers,error,ms,url=http.request(x,4,'','',1)
        self.assertIsNone(code);self.assertTrue(error);self.assertLess(ms,2000)

if __name__=='__main__': unittest.main()
