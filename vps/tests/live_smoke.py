"""Public live smoke test for CI. Print aggregate counts, never IPs or bodies."""
import pathlib,sys
from collections import Counter
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/'src'))
from service_probes import NativeHTTP,run
NativeHTTP()  # Fail explicitly if the runner has no native HTTP library.
rows=[]
run(3,[4,6],'','',10,{},rows.append)
for f in (4,6):
    selected=[r for r in rows if r['ip_version']==f]
    regions=[r for r in selected if r['kind']=='service_region']
    found={r['service'] for r in regions if r['country']}
    expected={r['service'] for r in regions}
    print(f'IPv{f}: {len(selected)} observations; {sum(bool(r["http_status"]) for r in selected)} with HTTP responses; {len(found)}/{len(expected)} service region signals')
    edge={r['service'] for r in selected if r['kind']=='service_edge_geo' and r['country']}-found
    market={r['service'] for r in selected if r['kind']=='storefront_region' and r['country']}-found
    print(f'  Additional signals: {len(edge)} edge-only, {len(market)} storefront without own region')
    for service in ('google','google_search','youtube','youtube_premium','youtube_music','gemini','chatgpt','claude','netflix','spotify','spotify_signup','twitch','reddit','disney','ookla','grok','grok_api','openai_api','anthropic_api','aistudio','notebooklm'):
        methods=[r for r in selected if r['service']==service and r['kind'] in ('service_region','service_edge_geo','storefront_region')]
        print('  '+service+': '+', '.join(r['method']+'='+(r['kind']+' marker' if r['country'] else (r['error'] or r['status'])) for r in methods))
    print('  states:', ', '.join(f'{k}={v}' for k,v in sorted(Counter(r['status'] for r in selected).items())))
assert any(r['http_status'] for r in rows),'No public HTTP endpoints responded; inspect CI networking'
assert not any(r['error']=='probe_internal_error' for r in rows),'Unexpected backend exception'
