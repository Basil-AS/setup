"""Optional, sequential measurements with an already installed Ookla CLI."""
import ipaddress
import json
import math
import subprocess
import sys
import shutil

# Public server IDs from regional benchmark references; operators may change.
RU = (1907, 2699, 4744, 2660, 6389, 6616, 1325)
WORLD = (64420, 61933, 41423, 32155, 13623, 48463)

def call(args, timeout):
    return subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True,
                          text=True, timeout=timeout, check=False)

def source_address(family):
    target = '1.1.1.1' if family == 4 else '2606:4700:4700::1111'
    try:
        result = call(['ip', '-j', '-'+str(family), 'route', 'get', target], 5)
        route = json.loads(result.stdout)[0]
        address = ipaddress.ip_address(route.get('prefsrc') or route.get('src'))
        return str(address) if address.version == family else None
    except (OSError, ValueError, TypeError, IndexError, KeyError, subprocess.TimeoutExpired):
        return None

def metric(value, factor=1):
    if type(value) not in (int,float) or not math.isfinite(value) or value < 0:
        return None
    return round(value*factor, 2)

def parse_result(raw, server_id, family):
    item = json.loads(raw)
    server = item['server']
    interface = item['interface']
    if str(server['id']) != str(server_id):
        raise ValueError('server_mismatch')
    if ipaddress.ip_address(interface['externalIp']).version != family:
        raise ValueError('family_mismatch')
    result = dict(status='measured', server_id=server_id, ip_version=family,
                  server=str(server.get('name') or ''), city=str(server.get('location') or ''),
                  country=str(server.get('country') or ''),
                  download_mbps=metric(item.get('download',{}).get('bandwidth'),8/1e6),
                  upload_mbps=metric(item.get('upload',{}).get('bandwidth'),8/1e6),
                  ping_ms=metric(item.get('ping',{}).get('latency')),
                  jitter_ms=metric(item.get('ping',{}).get('jitter')),
                  packet_loss_pct=metric(item.get('packetLoss')))
    if result['download_mbps'] is None or result['upload_mbps'] is None:
        raise ValueError('missing_measurement')
    if result['packet_loss_pct'] is not None and result['packet_loss_pct'] > 100:
        result['packet_loss_pct']=None
    return result

def run(region, families, bind='', proxy='', progress=False):
    if bind or proxy:
        yield dict(status='skipped',error='custom_route_not_supported')
        return
    cli=shutil.which('speedtest')
    try:
        version=call([cli,'--version'],5) if cli else None
    except (OSError, subprocess.TimeoutExpired):
        version=None
    if not version or version.returncode or 'Ookla' not in version.stdout:
        yield dict(status='skipped',error='ookla_cli_required')
        return
    ids=RU if region=='ru' else WORLD if region=='world' else RU+WORLD
    for family in families:
        address=source_address(family)
        if not address:
            yield dict(status='skipped',ip_version=family,error='no_source_address')
            continue
        for server_id in ids:
            base=dict(server_id=server_id,ip_version=family)
            if progress:
                print(f'Ookla · IPv{family} · #{server_id}',file=sys.stderr,flush=True)
            try:
                response=call([cli,'--format=json','--progress=no',
                               '--server-id='+str(server_id),'--ip='+address],60)
                if response.returncode:
                    # Never accept terms on behalf of the user or expose raw output.
                    error='cli_failed'
                    if 'license' in (response.stdout+response.stderr).lower() or 'gdpr' in (response.stdout+response.stderr).lower():
                        error='license_or_consent_required'
                    yield dict(base,status='unknown',error=error)
                    if error=='license_or_consent_required': return
                    continue
                yield parse_result(response.stdout,server_id,family)
            except subprocess.TimeoutExpired:
                yield dict(base,status='unknown',error='timeout')
            except (OSError,ValueError,TypeError,KeyError,AttributeError):
                yield dict(base,status='unknown',error='invalid_result')

if __name__=='__main__':
    for record in run(sys.argv[1],list(map(int,sys.argv[2].split())),sys.argv[3],sys.argv[4],len(sys.argv)>5 and sys.argv[5]=='1' and sys.stderr.isatty()):
        print(json.dumps(record,ensure_ascii=True),flush=True)
