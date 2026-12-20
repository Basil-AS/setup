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
        self.assertEqual(len(data),2*sum(x.level==1 for x in p.CATALOG))
        self.assertEqual(next(r for r in data if r['service']=='google' and r['ip_version']==4)['country'],'DE')
        self.assertIsNone(next(r for r in data if r['service']=='google' and r['ip_version']==6)['country'])
        self.assertTrue(all(r['transport']=='fixture' for r in data))
        self.assertFalse(self.result('google','accounts_region','',proxy=True)['family_verified'])
    def test_native_error(self):
        # No external traffic: the reserved local port is deliberately not in use.
        try: http=p.NativeHTTP()
        except (RuntimeError,OSError): self.skipTest('libcurl unavailable')
        x=p.P('test','test','local','https://127.0.0.1:1/')
        code,body,headers,error,ms,url=http.request(x,4,'','',1)
        self.assertIsNone(code);self.assertTrue(error);self.assertLess(ms,2000)

if __name__=='__main__': unittest.main()
