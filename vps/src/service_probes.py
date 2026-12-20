"""Independent, unauthenticated service observations; no remote code execution."""
import ctypes as C
import ctypes.util
import datetime as dt
import ipaddress
import json
import os
import re
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from html.parser import HTMLParser
from urllib.parse import urlencode, urlsplit, urlunsplit

# Generated ISO 3166-1 pairs and English names, not a GeoIP database.
ISO_DATA = [('AW', 'ABW', 'Aruba'), ('AF', 'AFG', 'Afghanistan', 'Islamic Republic of Afghanistan'), ('AO', 'AGO', 'Angola', 'Republic of Angola'), ('AI', 'AIA', 'Anguilla'), ('AX', 'ALA', 'Åland Islands'), ('AL', 'ALB', 'Albania', 'Republic of Albania'), ('AD', 'AND', 'Andorra', 'Principality of Andorra'), ('AE', 'ARE', 'United Arab Emirates'), ('AR', 'ARG', 'Argentina', 'Argentine Republic'), ('AM', 'ARM', 'Armenia', 'Republic of Armenia'), ('AS', 'ASM', 'American Samoa'), ('AQ', 'ATA', 'Antarctica'), ('TF', 'ATF', 'French Southern Territories'), ('AG', 'ATG', 'Antigua and Barbuda'), ('AU', 'AUS', 'Australia'), ('AT', 'AUT', 'Austria', 'Republic of Austria'), ('AZ', 'AZE', 'Azerbaijan', 'Republic of Azerbaijan'), ('BI', 'BDI', 'Burundi', 'Republic of Burundi'), ('BE', 'BEL', 'Belgium', 'Kingdom of Belgium'), ('BJ', 'BEN', 'Benin', 'Republic of Benin'), ('BQ', 'BES', 'Bonaire, Sint Eustatius and Saba'), ('BF', 'BFA', 'Burkina Faso'), ('BD', 'BGD', 'Bangladesh', "People's Republic of Bangladesh"), ('BG', 'BGR', 'Bulgaria', 'Republic of Bulgaria'), ('BH', 'BHR', 'Bahrain', 'Kingdom of Bahrain'), ('BS', 'BHS', 'Bahamas', 'Commonwealth of the Bahamas'), ('BA', 'BIH', 'Bosnia and Herzegovina', 'Republic of Bosnia and Herzegovina'), ('BL', 'BLM', 'Saint Barthélemy'), ('BY', 'BLR', 'Belarus', 'Republic of Belarus'), ('BZ', 'BLZ', 'Belize'), ('BM', 'BMU', 'Bermuda'), ('BO', 'BOL', 'Bolivia, Plurinational State of', 'Bolivia', 'Plurinational State of Bolivia'), ('BR', 'BRA', 'Brazil', 'Federative Republic of Brazil'), ('BB', 'BRB', 'Barbados'), ('BN', 'BRN', 'Brunei Darussalam'), ('BT', 'BTN', 'Bhutan', 'Kingdom of Bhutan'), ('BV', 'BVT', 'Bouvet Island'), ('BW', 'BWA', 'Botswana', 'Republic of Botswana'), ('CF', 'CAF', 'Central African Republic'), ('CA', 'CAN', 'Canada'), ('CC', 'CCK', 'Cocos (Keeling) Islands'), ('CH', 'CHE', 'Switzerland', 'Swiss Confederation'), ('CL', 'CHL', 'Chile', 'Republic of Chile'), ('CN', 'CHN', 'China', "People's Republic of China"), ('CI', 'CIV', "Côte d'Ivoire", "Republic of Côte d'Ivoire"), ('CM', 'CMR', 'Cameroon', 'Republic of Cameroon'), ('CD', 'COD', 'Congo, The Democratic Republic of the'), ('CG', 'COG', 'Congo', 'Republic of the Congo'), ('CK', 'COK', 'Cook Islands'), ('CO', 'COL', 'Colombia', 'Republic of Colombia'), ('KM', 'COM', 'Comoros', 'Union of the Comoros'), ('CV', 'CPV', 'Cabo Verde', 'Republic of Cabo Verde'), ('CR', 'CRI', 'Costa Rica', 'Republic of Costa Rica'), ('CU', 'CUB', 'Cuba', 'Republic of Cuba'), ('CW', 'CUW', 'Curaçao'), ('CX', 'CXR', 'Christmas Island'), ('KY', 'CYM', 'Cayman Islands'), ('CY', 'CYP', 'Cyprus', 'Republic of Cyprus'), ('CZ', 'CZE', 'Czechia', 'Czech Republic'), ('DE', 'DEU', 'Germany', 'Federal Republic of Germany'), ('DJ', 'DJI', 'Djibouti', 'Republic of Djibouti'), ('DM', 'DMA', 'Dominica', 'Commonwealth of Dominica'), ('DK', 'DNK', 'Denmark', 'Kingdom of Denmark'), ('DO', 'DOM', 'Dominican Republic'), ('DZ', 'DZA', 'Algeria', "People's Democratic Republic of Algeria"), ('EC', 'ECU', 'Ecuador', 'Republic of Ecuador'), ('EG', 'EGY', 'Egypt', 'Arab Republic of Egypt'), ('ER', 'ERI', 'Eritrea', 'the State of Eritrea'), ('EH', 'ESH', 'Western Sahara'), ('ES', 'ESP', 'Spain', 'Kingdom of Spain'), ('EE', 'EST', 'Estonia', 'Republic of Estonia'), ('ET', 'ETH', 'Ethiopia', 'Federal Democratic Republic of Ethiopia'), ('FI', 'FIN', 'Finland', 'Republic of Finland'), ('FJ', 'FJI', 'Fiji', 'Republic of Fiji'), ('FK', 'FLK', 'Falkland Islands (Malvinas)'), ('FR', 'FRA', 'France', 'French Republic'), ('FO', 'FRO', 'Faroe Islands'), ('FM', 'FSM', 'Micronesia, Federated States of', 'Federated States of Micronesia'), ('GA', 'GAB', 'Gabon', 'Gabonese Republic'), ('GB', 'GBR', 'United Kingdom', 'United Kingdom of Great Britain and Northern Ireland'), ('GE', 'GEO', 'Georgia'), ('GG', 'GGY', 'Guernsey'), ('GH', 'GHA', 'Ghana', 'Republic of Ghana'), ('GI', 'GIB', 'Gibraltar'), ('GN', 'GIN', 'Guinea', 'Republic of Guinea'), ('GP', 'GLP', 'Guadeloupe'), ('GM', 'GMB', 'Gambia', 'Republic of the Gambia'), ('GW', 'GNB', 'Guinea-Bissau', 'Republic of Guinea-Bissau'), ('GQ', 'GNQ', 'Equatorial Guinea', 'Republic of Equatorial Guinea'), ('GR', 'GRC', 'Greece', 'Hellenic Republic'), ('GD', 'GRD', 'Grenada'), ('GL', 'GRL', 'Greenland'), ('GT', 'GTM', 'Guatemala', 'Republic of Guatemala'), ('GF', 'GUF', 'French Guiana'), ('GU', 'GUM', 'Guam'), ('GY', 'GUY', 'Guyana', 'Republic of Guyana'), ('HK', 'HKG', 'Hong Kong', 'Hong Kong Special Administrative Region of China'), ('HM', 'HMD', 'Heard Island and McDonald Islands'), ('HN', 'HND', 'Honduras', 'Republic of Honduras'), ('HR', 'HRV', 'Croatia', 'Republic of Croatia'), ('HT', 'HTI', 'Haiti', 'Republic of Haiti'), ('HU', 'HUN', 'Hungary'), ('ID', 'IDN', 'Indonesia', 'Republic of Indonesia'), ('IM', 'IMN', 'Isle of Man'), ('IN', 'IND', 'India', 'Republic of India'), ('IO', 'IOT', 'British Indian Ocean Territory'), ('IE', 'IRL', 'Ireland'), ('IR', 'IRN', 'Iran, Islamic Republic of', 'Iran', 'Islamic Republic of Iran'), ('IQ', 'IRQ', 'Iraq', 'Republic of Iraq'), ('IS', 'ISL', 'Iceland', 'Republic of Iceland'), ('IL', 'ISR', 'Israel', 'State of Israel'), ('IT', 'ITA', 'Italy', 'Italian Republic'), ('JM', 'JAM', 'Jamaica'), ('JE', 'JEY', 'Jersey'), ('JO', 'JOR', 'Jordan', 'Hashemite Kingdom of Jordan'), ('JP', 'JPN', 'Japan'), ('KZ', 'KAZ', 'Kazakhstan', 'Republic of Kazakhstan'), ('KE', 'KEN', 'Kenya', 'Republic of Kenya'), ('KG', 'KGZ', 'Kyrgyzstan', 'Kyrgyz Republic'), ('KH', 'KHM', 'Cambodia', 'Kingdom of Cambodia'), ('KI', 'KIR', 'Kiribati', 'Republic of Kiribati'), ('KN', 'KNA', 'Saint Kitts and Nevis'), ('KR', 'KOR', 'Korea, Republic of', 'South Korea'), ('KW', 'KWT', 'Kuwait', 'State of Kuwait'), ('LA', 'LAO', "Lao People's Democratic Republic", 'Laos'), ('LB', 'LBN', 'Lebanon', 'Lebanese Republic'), ('LR', 'LBR', 'Liberia', 'Republic of Liberia'), ('LY', 'LBY', 'Libya'), ('LC', 'LCA', 'Saint Lucia'), ('LI', 'LIE', 'Liechtenstein', 'Principality of Liechtenstein'), ('LK', 'LKA', 'Sri Lanka', 'Democratic Socialist Republic of Sri Lanka'), ('LS', 'LSO', 'Lesotho', 'Kingdom of Lesotho'), ('LT', 'LTU', 'Lithuania', 'Republic of Lithuania'), ('LU', 'LUX', 'Luxembourg', 'Grand Duchy of Luxembourg'), ('LV', 'LVA', 'Latvia', 'Republic of Latvia'), ('MO', 'MAC', 'Macao', 'Macao Special Administrative Region of China'), ('MF', 'MAF', 'Saint Martin (French part)'), ('MA', 'MAR', 'Morocco', 'Kingdom of Morocco'), ('MC', 'MCO', 'Monaco', 'Principality of Monaco'), ('MD', 'MDA', 'Moldova, Republic of', 'Moldova', 'Republic of Moldova'), ('MG', 'MDG', 'Madagascar', 'Republic of Madagascar'), ('MV', 'MDV', 'Maldives', 'Republic of Maldives'), ('MX', 'MEX', 'Mexico', 'United Mexican States'), ('MH', 'MHL', 'Marshall Islands', 'Republic of the Marshall Islands'), ('MK', 'MKD', 'North Macedonia', 'Republic of North Macedonia'), ('ML', 'MLI', 'Mali', 'Republic of Mali'), ('MT', 'MLT', 'Malta', 'Republic of Malta'), ('MM', 'MMR', 'Myanmar', 'Republic of Myanmar'), ('ME', 'MNE', 'Montenegro'), ('MN', 'MNG', 'Mongolia'), ('MP', 'MNP', 'Northern Mariana Islands', 'Commonwealth of the Northern Mariana Islands'), ('MZ', 'MOZ', 'Mozambique', 'Republic of Mozambique'), ('MR', 'MRT', 'Mauritania', 'Islamic Republic of Mauritania'), ('MS', 'MSR', 'Montserrat'), ('MQ', 'MTQ', 'Martinique'), ('MU', 'MUS', 'Mauritius', 'Republic of Mauritius'), ('MW', 'MWI', 'Malawi', 'Republic of Malawi'), ('MY', 'MYS', 'Malaysia'), ('YT', 'MYT', 'Mayotte'), ('NA', 'NAM', 'Namibia', 'Republic of Namibia'), ('NC', 'NCL', 'New Caledonia'), ('NE', 'NER', 'Niger', 'Republic of the Niger'), ('NF', 'NFK', 'Norfolk Island'), ('NG', 'NGA', 'Nigeria', 'Federal Republic of Nigeria'), ('NI', 'NIC', 'Nicaragua', 'Republic of Nicaragua'), ('NU', 'NIU', 'Niue'), ('NL', 'NLD', 'Netherlands', 'Kingdom of the Netherlands'), ('NO', 'NOR', 'Norway', 'Kingdom of Norway'), ('NP', 'NPL', 'Nepal', 'Federal Democratic Republic of Nepal'), ('NR', 'NRU', 'Nauru', 'Republic of Nauru'), ('NZ', 'NZL', 'New Zealand'), ('OM', 'OMN', 'Oman', 'Sultanate of Oman'), ('PK', 'PAK', 'Pakistan', 'Islamic Republic of Pakistan'), ('PA', 'PAN', 'Panama', 'Republic of Panama'), ('PN', 'PCN', 'Pitcairn'), ('PE', 'PER', 'Peru', 'Republic of Peru'), ('PH', 'PHL', 'Philippines', 'Republic of the Philippines'), ('PW', 'PLW', 'Palau', 'Republic of Palau'), ('PG', 'PNG', 'Papua New Guinea', 'Independent State of Papua New Guinea'), ('PL', 'POL', 'Poland', 'Republic of Poland'), ('PR', 'PRI', 'Puerto Rico'), ('KP', 'PRK', "Korea, Democratic People's Republic of", 'North Korea', "Democratic People's Republic of Korea"), ('PT', 'PRT', 'Portugal', 'Portuguese Republic'), ('PY', 'PRY', 'Paraguay', 'Republic of Paraguay'), ('PS', 'PSE', 'Palestine, State of', 'the State of Palestine'), ('PF', 'PYF', 'French Polynesia'), ('QA', 'QAT', 'Qatar', 'State of Qatar'), ('RE', 'REU', 'Réunion'), ('RO', 'ROU', 'Romania'), ('RU', 'RUS', 'Russian Federation'), ('RW', 'RWA', 'Rwanda', 'Rwandese Republic'), ('SA', 'SAU', 'Saudi Arabia', 'Kingdom of Saudi Arabia'), ('SD', 'SDN', 'Sudan', 'Republic of the Sudan'), ('SN', 'SEN', 'Senegal', 'Republic of Senegal'), ('SG', 'SGP', 'Singapore', 'Republic of Singapore'), ('GS', 'SGS', 'South Georgia and the South Sandwich Islands'), ('SH', 'SHN', 'Saint Helena, Ascension and Tristan da Cunha'), ('SJ', 'SJM', 'Svalbard and Jan Mayen'), ('SB', 'SLB', 'Solomon Islands'), ('SL', 'SLE', 'Sierra Leone', 'Republic of Sierra Leone'), ('SV', 'SLV', 'El Salvador', 'Republic of El Salvador'), ('SM', 'SMR', 'San Marino', 'Republic of San Marino'), ('SO', 'SOM', 'Somalia', 'Federal Republic of Somalia'), ('PM', 'SPM', 'Saint Pierre and Miquelon'), ('RS', 'SRB', 'Serbia', 'Republic of Serbia'), ('SS', 'SSD', 'South Sudan', 'Republic of South Sudan'), ('ST', 'STP', 'Sao Tome and Principe', 'Democratic Republic of Sao Tome and Principe'), ('SR', 'SUR', 'Suriname', 'Republic of Suriname'), ('SK', 'SVK', 'Slovakia', 'Slovak Republic'), ('SI', 'SVN', 'Slovenia', 'Republic of Slovenia'), ('SE', 'SWE', 'Sweden', 'Kingdom of Sweden'), ('SZ', 'SWZ', 'Eswatini', 'Kingdom of Eswatini'), ('SX', 'SXM', 'Sint Maarten (Dutch part)'), ('SC', 'SYC', 'Seychelles', 'Republic of Seychelles'), ('SY', 'SYR', 'Syrian Arab Republic', 'Syria'), ('TC', 'TCA', 'Turks and Caicos Islands'), ('TD', 'TCD', 'Chad', 'Republic of Chad'), ('TG', 'TGO', 'Togo', 'Togolese Republic'), ('TH', 'THA', 'Thailand', 'Kingdom of Thailand'), ('TJ', 'TJK', 'Tajikistan', 'Republic of Tajikistan'), ('TK', 'TKL', 'Tokelau'), ('TM', 'TKM', 'Turkmenistan'), ('TL', 'TLS', 'Timor-Leste', 'Democratic Republic of Timor-Leste'), ('TO', 'TON', 'Tonga', 'Kingdom of Tonga'), ('TT', 'TTO', 'Trinidad and Tobago', 'Republic of Trinidad and Tobago'), ('TN', 'TUN', 'Tunisia', 'Republic of Tunisia'), ('TR', 'TUR', 'Türkiye', 'Republic of Türkiye'), ('TV', 'TUV', 'Tuvalu'), ('TW', 'TWN', 'Taiwan, Province of China', 'Taiwan'), ('TZ', 'TZA', 'Tanzania, United Republic of', 'Tanzania', 'United Republic of Tanzania'), ('UG', 'UGA', 'Uganda', 'Republic of Uganda'), ('UA', 'UKR', 'Ukraine'), ('UM', 'UMI', 'United States Minor Outlying Islands'), ('UY', 'URY', 'Uruguay', 'Eastern Republic of Uruguay'), ('US', 'USA', 'United States', 'United States of America'), ('UZ', 'UZB', 'Uzbekistan', 'Republic of Uzbekistan'), ('VA', 'VAT', 'Holy See (Vatican City State)'), ('VC', 'VCT', 'Saint Vincent and the Grenadines'), ('VE', 'VEN', 'Venezuela, Bolivarian Republic of', 'Venezuela', 'Bolivarian Republic of Venezuela'), ('VG', 'VGB', 'Virgin Islands, British', 'British Virgin Islands'), ('VI', 'VIR', 'Virgin Islands, U.S.', 'Virgin Islands of the United States'), ('VN', 'VNM', 'Viet Nam', 'Vietnam', 'Socialist Republic of Viet Nam'), ('VU', 'VUT', 'Vanuatu', 'Republic of Vanuatu'), ('WF', 'WLF', 'Wallis and Futuna'), ('WS', 'WSM', 'Samoa', 'Independent State of Samoa'), ('YE', 'YEM', 'Yemen', 'Republic of Yemen'), ('ZA', 'ZAF', 'South Africa', 'Republic of South Africa'), ('ZM', 'ZMB', 'Zambia', 'Republic of Zambia'), ('ZW', 'ZWE', 'Zimbabwe', 'Republic of Zimbabwe')]
COUNTRIES = {token.casefold(): row[0] for row in ISO_DATA for token in row}
COUNTRIES.update({'united states of america':'US','usa':'US','uk':'GB','united kingdom':'GB',
                  'russia':'RU','south korea':'KR','north korea':'KP','vietnam':'VN',
                  'taiwan':'TW','iran':'IR','czech republic':'CZ','turkey':'TR','bolivia':'BO'})

def country(value):
    return COUNTRIES.get(value.strip().casefold()) if isinstance(value,str) else None

def at(obj, path):
    try:
        for key in path.split('.'):
            obj = obj[int(key)] if isinstance(obj,list) else obj[key]
        return obj
    except (KeyError, IndexError, TypeError, ValueError):
        return None

def decode(body):
    try:
        return json.loads((body[4:] if body.startswith(")]}'") else body).strip())
    except (ValueError, TypeError):
        return None

def match(pattern, body):
    values = set(re.findall(pattern,body,re.I))
    return next(iter(values)) if len(values)==1 else None

class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.regions=[]
        self.footer=[]
        self.footer_depth=0
        self.text=[]
    def handle_starttag(self,tag,attrs):
        attrs=dict(attrs)
        if tag=='input' and attrs.get('name')=='region':
            self.regions.append(attrs.get('value',''))
        if self.footer_depth:
            self.footer_depth+=1
        elif 'uU7dJb' in attrs.get('class','').split():
            self.footer_depth=1
    def handle_endtag(self,tag):
        if self.footer_depth:
            self.footer_depth-=1
    def handle_data(self,data):
        self.text.append(data)
        if self.footer_depth:
            self.footer.append(data)

@dataclass(frozen=True)
class Probe:
    service: str
    label: str
    method: str
    url: str
    parser: str = 'http'
    kind: str = 'service_region'
    level: int = 2
    data: str = ''
    headers: tuple = ()
    path: str = ''

def P(s,l,m,u,p='http',k='service_region',n=2,**kw):
    return Probe(s,l,m,u,p,k,n,**kw)

CATALOG = [
 P('ipify','ipify','observed_ip','https://api64.ipify.org?format=json','http','egress',1),
 P('ifconfig','ifconfig.co','observed_ip','https://ifconfig.co/json','http','egress',2),
 P('ipinfo_exit','IPinfo','observed_ip','https://ipinfo.io/json','http','egress',2),
 P('cloudflare_exit','Cloudflare','observed_ip','https://www.cloudflare.com/cdn-cgi/trace','http','egress',1),
 P('google','Google Accounts','accounts_region','https://accounts.google.com/v3/signin/identifier?flowName=GlifSetupAndroid','accounts',n=1),
 P('youtube','YouTube','sw_data','https://www.youtube.com/sw.js_data','json',n=1,path='0.2.0.0.1'),
 P('youtube','YouTube','html_region','https://www.youtube.com/','regex',n=1,path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('gemini','Gemini','rpc_location','https://gemini.google.com/_/BardChatUi/data/batchexecute','rpc',n=1,
   data=urlencode({'f.req':json.dumps([[['K4WWud',json.dumps([[0],['en-US']]),None,'generic']]])}),
   headers=('Content-Type: application/x-www-form-urlencoded',)),
 P('gemini','Gemini','html_alpha3','https://gemini.google.com/','regex',n=1,path=r',2,1,200,"([A-Z]{3})"'),
 P('google_terms','Google Terms','country_version','https://policies.google.com/terms?hl=en','terms','service_region',1),
 P('google_search','Google Search','homepage_footer','https://www.google.com/?hl=en','footer',n=2),
 P('google_search','Google Search','serp_ip_location','https://www.google.com/search?q=weather&hl=en&pws=0','serp',n=2),
 P('google_play','Google Play','footer','https://play.google.com/store','play',n=2),
 P('chatgpt','ChatGPT','bootstrap_region','https://ab.chatgpt.com/v1/initialize','json',n=1,path='derived_fields.country',data='{}',headers=('Content-Type: application/json',)),
 P('chatgpt','ChatGPT','web','https://chatgpt.com/','http','availability',1),
 P('claude','Claude','bootstrap','https://claude.ai/api/bootstrap','json',n=1,path='statsig.user.country',headers=('Anthropic-Client-Platform: android',)),
 P('claude','Claude','web','https://claude.ai/','http','availability',1),
 P('netflix','Netflix','title_region','https://www.netflix.com/title/81280792','regex',path=r'"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Z]{2})"'),
 P('netflix','Netflix / Fast','client_location','https://api.fast.com/netflix/speedtest/v2?https=true&urlCount=1','json',path='client.location.country'),
 P('spotify','Spotify','accounts_status','https://accounts.spotify.com/status','regex',path=r'"geoLocationCountryCode"\s*:\s*"([A-Z]{2})"'),
 P('spotify','Spotify','signup_region','https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1','json',path='country'),
 P('twitch','Twitch','page_region','https://www.twitch.tv/','regex',path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('reddit','Reddit','not_found_region','https://www.reddit.com/api/v1/not-found','regex',path=r'country code:\s*([A-Z]{2})'),
 P('tiktok','TikTok','privacy_region','https://www.tiktok.com/api/v1/web-cookie-privacy/config?appId=1988','json',path='body.appProps.region'),
 P('apple','Apple','gcc','https://gspe1-ssl.ls.apple.com/pep/gcc','plain'),
 P('steam','Steam','country_cookie','https://store.steampowered.com/','cookie',path=r'(?im)^set-cookie:\s*steamCountry=([A-Z]{2})(?:%|;|$)'),
 P('microsoft','Microsoft','login_country','https://login.live.com/','regex',path=r'"sRequestCountry"\s*:\s*"([A-Z]{2})"'),
 P('bing','Bing','page_region','https://www.bing.com/search?q=weather','regex',path=r'\bRegion\s*:\s*"([A-Z]{2})"'),
 P('jetbrains','JetBrains','geo','https://data.services.jetbrains.com/geo','json',path='code'),
 P('ookla','Ookla','sdk_location','https://www.speedtest.net/api/js/config-sdk','json',path='location.countryCode'),
 P('playstation','PlayStation','country_cookie','https://www.playstation.com/','cookie',path=r'(?im)^set-cookie:\s*country=([A-Z]{2})(?:;|$)'),
 P('primevideo','Prime Video','territory','https://www.primevideo.com/','regex',path=r'"currentTerritory"\s*:\s*"([A-Z]{2})"'),
 P('deezer','Deezer','offers_region','https://www.deezer.com/en/offers','regex',path=r"'country':\s*'([A-Z]{2})'"),
 P('paramount','Paramount+','redirect_territory','https://www.paramountplus.com/','redirect_country',n=3),
 P('disney','Disney+','page_country','https://www.disneyplus.com/','regex',path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('max','HBO Max','page_territory','https://www.max.com/','regex',n=3,path=r'"currentLocationTerritory"\s*:\s*"([A-Z]{2})"'),
 P('youtube_premium','YouTube Premium','landing','https://www.youtube.com/premium','http','availability'),
 P('youtube_music','YouTube Music','landing','https://music.youtube.com/','http','availability'),
 P('google_search','Google Search','search_http','https://www.google.com/search?q=weather&hl=en&pws=0','http','availability'),
 P('gemini','Gemini','web','https://gemini.google.com/','http','availability',1),
 P('aistudio','Google AI Studio','web','https://aistudio.google.com/','http','availability'),
 P('notebooklm','NotebookLM','web','https://notebooklm.google.com/','http','availability'),
 P('youtube_cdn','YouTube CDN','mapping','https://redirector.googlevideo.com/report_mapping?di=no','cdn_node','cdn',2),
 P('cloudflare_geo','Cloudflare GeoIP','trace_country','https://www.cloudflare.com/cdn-cgi/trace','regex','geoip',2,path=r'(?m)^loc=([A-Z]{2})$'),
 P('cloudflare_cdn','Cloudflare CDN','trace','https://www.cloudflare.com/cdn-cgi/trace','trace_cdn','cdn',2),
]
for s,l,u in [
 ('gemini_api','Gemini API','https://generativelanguage.googleapis.com/v1beta/models'),
 ('openai_api','OpenAI API','https://api.openai.com/v1/models'),
 ('anthropic_api','Anthropic API','https://api.anthropic.com/v1/models'),
 ('grok_api','Grok API','https://api.x.ai/v1/models'),
 ('qwen_api','Qwen API','https://dashscope-intl.aliyuncs.com/compatible-mode/v1/models'),
 ('qwen_cn','Qwen CN API','https://dashscope.aliyuncs.com/compatible-mode/v1/models'),
 ('kimi_api','Kimi API','https://api.moonshot.ai/v1/models'),
 ('kimi_cn','Kimi CN API','https://api.moonshot.cn/v1/models'),
 ('glm_api','GLM API','https://api.z.ai/api/paas/v4/models'),
 ('glm_cn','GLM CN API','https://open.bigmodel.cn/api/paas/v4/models'),
 ('minimax_api','MiniMax API','https://api.minimax.io/v1/models'),
 ('minimax_cn','MiniMax CN API','https://api.minimaxi.com/v1/models'),
 ('doubao_api','Doubao API','https://ark.cn-beijing.volces.com/api/v3/models'),
 ('siliconflow_api','SiliconFlow API','https://api.siliconflow.cn/v1/models'),
 ('deepseek_api','DeepSeek API','https://api.deepseek.com/models'),
 ('mistral_api','Mistral API','https://api.mistral.ai/v1/models'),
 ('perplexity_api','Perplexity API','https://api.perplexity.ai/models'),
]:
    CATALOG.append(P(s,l,'api_http',u,'http','availability',3 if s not in ('gemini_api','openai_api','anthropic_api','grok_api') else 2,
                     headers=('anthropic-version: 2023-06-01',) if s=='anthropic_api' else ()))

for s,l,u,n in [
 ('disney','Disney+','https://www.disneyplus.com/',2),('netflix','Netflix','https://www.netflix.com/',2),
 ('spotify','Spotify','https://open.spotify.com/',2),('spotify_signup','Spotify Signup','https://www.spotify.com/signup',2),
 ('reddit_guest','Reddit Guest','https://www.reddit.com/',2),('hulu','Hulu','https://www.hulu.com/',3),
 ('max','HBO Max','https://www.max.com/',3),('amazon','Amazon','https://www.amazon.com/',3),
 ('grok','Grok','https://grok.com/',3),('qwen','Qwen','https://chat.qwen.ai/',3),
 ('perplexity','Perplexity','https://www.perplexity.ai/',3),('deepseek','DeepSeek','https://chat.deepseek.com/',3),
 ('mistral','Le Chat','https://chat.mistral.ai/',3),('copilot','Copilot','https://copilot.microsoft.com/',3),
 ('dazn','DAZN','https://www.dazn.com/',3),('paramount','Paramount+','https://www.paramountplus.com/',3),
 ('bbc','BBC iPlayer','https://www.bbc.co.uk/iplayer',3),('itvx','ITVX','https://www.itv.com/',3),
 ('peacock','Peacock','https://www.peacocktv.com/',3),('crunchyroll','Crunchyroll','https://www.crunchyroll.com/',3),
 ('apple_tv','Apple TV','https://tv.apple.com/',3),('discovery','Discovery+','https://www.discoveryplus.com/',3),
 ('bilibili','Bilibili','https://www.bilibili.com/',3),('iqiyi','iQIYI','https://www.iq.com/',3),
 ('abema','ABEMA','https://abema.tv/',3),('tver','TVer','https://tver.jp/',3),
 ('niconico','Niconico','https://www.nicovideo.jp/',3),('viu','Viu','https://www.viu.com/',3),
 ('hotstar','JioHotstar','https://www.hotstar.com/',3),('sonyliv','SonyLIV','https://www.sonyliv.com/',3),
 ('ivi','Ivi','https://www.ivi.ru/',3),('kinopoisk','Kinopoisk','https://www.kinopoisk.ru/',3),
 ('vk','VK Video','https://vkvideo.ru/',3),('rutube','Rutube','https://rutube.ru/',3),
 ('pandora','Pandora','https://www.pandora.com/',3),('tidal','Tidal','https://tidal.com/',3),
 ('soundcloud','SoundCloud','https://soundcloud.com/',3),('bandcamp','Bandcamp','https://bandcamp.com/',3),
 ('espn','ESPN','https://www.espn.com/',3),('nba','NBA','https://www.nba.com/',3),
 ('f1','F1 TV','https://f1tv.formula1.com/',3),('fubo','Fubo','https://www.fubo.tv/',3),
 ('crave','Crave','https://www.crave.ca/',3),('stan','Stan','https://www.stan.com.au/',3),
 ('tvnz','TVNZ','https://www.tvnz.co.nz/',3),('showmax','Showmax','https://www.showmax.com/',3),
 ('wavve','Wavve','https://www.wavve.com/',3),('tving','TVING','https://www.tving.com/',3),
 ('coupang','Coupang Play','https://www.coupangplay.com/',3),('mytv','myTV SUPER','https://www.mytvsuper.com/',3),
 ('now','NOW','https://www.nowtv.com/',3),('sky','Sky','https://www.sky.com/',3),
 ('joyn','Joyn','https://www.joyn.de/',3),('rtl','RTL+','https://plus.rtl.de/',3),
 ('arte','ARTE','https://www.arte.tv/',3),('canal','CANAL+','https://www.canalplus.com/',3),
]:
    CATALOG.append(P(s,l,'landing',u,'http','availability',n))

# Explicit-IP databases. These never fill missing service country markers.
GEO = [
 ('country_is','country.is','https://api.country.is/{ip}','country'),
 ('geojs','GeoJS','https://get.geojs.io/v1/ip/geo/{ip}.json','country_code'),
 ('ipapi_co','ipapi.co','https://ipapi.co/{ip}/json/','country_code'),
 ('ipapi_is','ipapi.is','https://api.ipapi.is/?q={ip}','location.country_code'),
 ('ipinfo','IPinfo','https://ipinfo.io/{ip}/json','country'),
 ('ipquery','IPQuery','https://api.ipquery.io/{ip}','location.country_code'),
 ('ipwho','ipwho.is','https://ipwho.is/{ip}','country_code'),
 ('ip2location','IP2Location','https://api.ip2location.io/?ip={ip}','country_code'),
 ('ipapi_demo','IP-API demo','https://demo.ip-api.com/json/{ip}','countryCode'),
 ('ripe','RIPE registry','https://stat.ripe.net/data/rir-geo/data.json?resource={ip}','data.located_resources.0.locations.0.country'),
]

def extract(p,body,headers,effective=None):
    val=city=node=None
    obj=decode(body)
    if p.parser=='json':
        val=at(obj,p.path)
        if p.kind in ('geoip','registry') and isinstance(obj,dict) and (obj.get('success') is False or obj.get('error')): return None,None,None
        if p.service=='claude':
            val=val or at(obj,'country') or at(obj,'region.country')
        city=at(obj,'city') or at(obj,'location.city')
    elif p.parser=='regex':
        val=match(p.path,body)
    elif p.parser=='cookie':
        val=match(p.path,headers)
    elif p.parser=='plain':
        val=body.strip()
    elif p.parser=='rpc':
        for line in body.splitlines():
            if 'K4WWud' not in line: continue
            rows=decode(line)
            if not isinstance(rows,list): continue
            for row in rows:
                if isinstance(row,list) and len(row)>2 and row[1]=='K4WWud':
                    loc=at(decode(row[2]),'0.0')
                    if isinstance(loc,str):
                        bits=loc.rsplit(',',1)
                        val=bits[-1].strip()
                        city=bits[0].strip() if len(bits)>1 else None
    elif p.parser in ('accounts','footer','terms','serp','play'):
        page=Page(); page.feed(body)
        txt=' '.join(' '.join(page.text).split())
        if p.parser=='accounts':
            vals={country(v) for v in page.regions if country(v)}
            val=next(iter(vals)) if len(vals)==1 else None
        elif p.parser=='footer': val=' '.join(page.footer).strip()
        elif p.parser=='terms':
            val=match(r'Country version:\s*([^<\n]{1,80})',body)
            if val is None:
                near=txt.partition('Country version:')[2].strip()
                matches=[token for token,code in COUNTRIES.items() if len(token)>3 and near.casefold().startswith(token+' ')]
                if matches: val=max(matches,key=len)
        elif p.parser=='serp':
            # Only explicit attribution, never locale or language.
            loc=match(r'([^<>]{1,100})</[^>]+>\s*[^<]{0,20}<[^>]+>\s*From your internet address',body)
            if loc:
                bits=loc.rsplit(',',1); val=bits[-1]; city=bits[0] if len(bits)>1 else None
        elif p.parser=='play': val=match(r'<div class="yVZQTb">([^<(]+)',body)
    elif p.parser=='redirect_country':
        dest=urlsplit(effective or '')
        if dest.hostname in ('www.paramountplus.com','paramountplus.com'):
            prefix=dest.path.strip('/').split('/')[0]
            val=prefix if len(prefix)==2 else None
    elif p.parser=='cdn_node':
        node=match(r'=>\s*([a-z0-9._-]+)',body)
    elif p.parser=='trace_cdn':
        node=match(r'(?m)^colo=([A-Z]{3})$',body)
    return country(val), city if isinstance(city,str) and country(val) else None, node

CHALLENGE=('cf_chl_opt','cf-browser-verification','<title>just a moment','unusual traffic from your computer network','g-recaptcha')
BLOCK=('unsupported_country_region_territory','country, region, or territory not supported',
       'not available in your country','not available in your region','not offered in your country',
       'not available in your area','forbidden location')

def classify(p,family,code,body,headers,error=None,ms=None,effective=None,proxy=False,transport='native'):
    r=dict(service=p.service,label=p.label,method=p.method,kind=p.kind,source=p.url,http_method='POST' if p.data else 'GET',
           country=None,city=None,node=None,ip_version=family,family='IPv'+str(family),http_status=code,
           latency_ms=ms,status='unknown',error=error,parser_version='2',effective_url=effective,
           family_verified=not proxy,signal_scope=('edge' if p.kind=='cdn' else ('explicit_ip_database' if p.method=='explicit_ip' else 'provider_observed_location') if p.kind=='geoip' else 'registration' if p.kind=='registry' else 'observed_exit' if p.kind=='egress' else 'http_only' if p.kind=='availability' else 'service_signaled_region'),transport=transport,checked_at_utc=dt.datetime.now(dt.timezone.utc).isoformat())
    # Redirect query strings can contain ephemeral identifiers; export only origin/path.
    if effective:
        u=urlsplit(effective)
        r['effective_url']=urlunsplit((u.scheme,u.netloc,u.path,'',''))
    obj=decode(body)
    observed=at(obj,'ip') or at(obj,'query') or at(obj,'client.ip') or at(obj,'location.ip')
    if p.service.startswith('cloudflare_'):
        observed=match(r'(?m)^ip=([^\r\n]+)$',body)
    try: r['observed_ip']=str(ipaddress.ip_address(observed))
    except (ValueError,TypeError): r['observed_ip']=None
    if p.method=='explicit_ip':
        # The URL is constructed solely from a validated IP address.
        r['queried_ip']=None
        for part in re.split(r'[/=?&]',p.url):
            try: r['queried_ip']=str(ipaddress.ip_address(part));break
            except ValueError: pass
        if r['observed_ip'] and r['queried_ip'] and r['observed_ip']!=r['queried_ip']:
            r['error']='provider_ip_mismatch';return r
    lower=body.lower()
    if error: return r
    if any(x in lower for x in CHALLENGE) or (effective and urlsplit(effective).path.startswith('/sorry/')):
        r['error']='challenge'; return r
    if p.kind=='egress':
        if code==200 and r['observed_ip']:
            observed_family=ipaddress.ip_address(r['observed_ip']).version
            r.update(status='ip_observed',error=None,family_verified=observed_family==family)
        else: r['error']='observed_ip_unavailable'
        return r
    if p.kind=='availability':
        path=urlsplit(effective or '').path.casefold()
        if any(x in path for x in ('/servicerestricted','/unavailable','/geo-blocked','/region-restricted')):
            r['error']='restriction_redirect'; return r
        if any(x in lower for x in BLOCK): r.update(status='region_rejected',error='explicit_region_message')
        elif code==401: r.update(status='auth_required',error='credentials_not_supplied')
        elif code and 200<=code<300: r.update(status='http_reachable',error='account_or_playback_not_verified')
        else: r['error']='http_'+str(code)
        return r
    if code in (401,403,429) or not code or not (200<=code<300 or (p.service=='reddit' and code==404)):
        r['error']='http_'+str(code); return r
    try: c,city,node=extract(p,body,headers,effective)
    except (ValueError,TypeError,AttributeError,IndexError): c=city=node=None
    if c or node:
        r.update(country=c,city=city,node=node,status='marker_observed',error=None)
    else: r['error']='marker_unavailable'
    return r

class NativeHTTP:
    """libcurl easy API. Each request starts with a fresh handle, no cookie jar."""
    def __init__(self):
        lib=ctypes.util.find_library('curl')
        if not lib: raise RuntimeError('libcurl unavailable')
        self.lib=C.CDLL(lib)
        self.lib.curl_global_init.argtypes=[C.c_long]
        if self.lib.curl_global_init(3): raise RuntimeError('libcurl initialization failed')
        self.lib.curl_easy_init.restype=C.c_void_p
        self.lib.curl_easy_setopt.argtypes=[C.c_void_p,C.c_int]
        self.lib.curl_easy_getinfo.argtypes=[C.c_void_p,C.c_int]
        self.lib.curl_easy_perform.argtypes=[C.c_void_p]
        self.lib.curl_easy_cleanup.argtypes=[C.c_void_p]
        self.lib.curl_slist_append.argtypes=[C.c_void_p,C.c_char_p]
        self.lib.curl_slist_append.restype=C.c_void_p
        self.lib.curl_slist_free_all.argtypes=[C.c_void_p]
        self.lib.curl_easy_strerror.argtypes=[C.c_int]
        self.lib.curl_easy_strerror.restype=C.c_char_p

    def request(self,p,family,bind,proxy,timeout):
        start=time.monotonic(); lib=self.lib; handle=lib.curl_easy_init()
        if not handle: return None,'','','init_failed',0,None
        body=bytearray(); headers=bytearray(); slist=None; keepalive=[]
        CALLBACK=C.CFUNCTYPE(C.c_size_t,C.c_void_p,C.c_size_t,C.c_size_t,C.c_void_p)
        @CALLBACK
        def on_body(ptr,size,n,_):
            count=size*n
            if len(body)+count>3_000_000: return 0
            body.extend(C.string_at(ptr,count)); return count
        @CALLBACK
        def on_header(ptr,size,n,_):
            count=size*n
            data=C.string_at(ptr,count)
            if data.startswith(b'HTTP/'):
                headers.clear(); body.clear()
            if len(headers)+count>100_000: return 0
            headers.extend(data); return count
        def opt(key,value):
            if isinstance(value,str):
                value=C.c_char_p(value.encode()); keepalive.append(value)
            if isinstance(value,int): value=C.c_long(value)
            if lib.curl_easy_setopt(handle,key,value): raise RuntimeError('libcurl_setopt_'+str(key))
        try:
            # CURLOPT_* ABI constants. TLS verification remains enabled.
            for k,v in [(10002,p.url),(10004,proxy or ''),(10177,''),(113,1 if family==4 else 2),
                        (99,1),(155,timeout*1000),(156,min(4,timeout)*1000),(52,1),(68,4),
                        (181,2),(182,2),(10018,'Mozilla/5.0'),(10102,''),(20011,on_body),(20079,on_header)]:
                opt(k,v)
            if bind: opt(10062,bind)
            for h in ('Accept-Language: en-US',*p.headers):
                new=lib.curl_slist_append(slist,h.encode())
                if not new: raise RuntimeError('header_allocation_failed')
                slist=new
            opt(10023,C.c_void_p(slist))
            if p.data:
                opt(10015,p.data); opt(60,len(p.data.encode()))
            rc=lib.curl_easy_perform(handle)
            code=C.c_long(); url=C.c_char_p()
            lib.curl_easy_getinfo(handle,0x200002,C.byref(code))
            lib.curl_easy_getinfo(handle,0x100001,C.byref(url))
            error=lib.curl_easy_strerror(rc).decode(errors='replace') if rc else None
            return code.value or None,body.decode(errors='replace'),headers.decode(errors='replace'),error,round((time.monotonic()-start)*1000),url.value.decode(errors='replace') if url.value else None
        except RuntimeError as e:
            return None,'','',str(e),round((time.monotonic()-start)*1000),None
        finally:
            lib.curl_easy_cleanup(handle)
            if slist: lib.curl_slist_free_all(slist)

def execute(p,family,http,bind='',proxy='',timeout=8,fixture=None):
    if fixture is not None:
        data=fixture.get(p.service+'/'+p.method+'/'+str(family),fixture.get(p.service+'/'+p.method,{}))
        args=(data.get('code'),data.get('body',''),data.get('headers',''),data.get('error','fixture_missing' if not data else None),0,p.url)
    elif http is None:
        args=(None,'','','libcurl_unavailable',None,None)
    else:
        args=http.request(p,family,bind,proxy,timeout)
    return classify(p,family,*args,proxy=bool(proxy),transport='fixture' if fixture is not None else 'native')

def run(level,families,bind,proxy,timeout,addresses,emit,progress=lambda done,total:None,fixture=None):
    selected=[(p,f) for p in CATALOG if p.level<=level for f in families]
    if level>=2:
        for f in families:
            try: addr=ipaddress.ip_address(addresses.get(f,''))
            except ValueError: continue
            if addr.version!=f or proxy: continue
            for s,l,u,path in GEO:
                p=P(s,l,'explicit_ip',u.format(ip=addr),'json','registry' if s=='ripe' else 'geoip',path=path)
                selected.append((p,f))
    try: http=NativeHTTP() if fixture is None else None
    except (OSError,RuntimeError): http=None
    results=[None]*len(selected)
    with ThreadPoolExecutor(max_workers=8) as pool:
        pending={pool.submit(execute,p,f,http,bind,proxy,timeout,fixture):i for i,(p,f) in enumerate(selected)}
        for done,job in enumerate(as_completed(pending),1):
            results[pending[job]]=job.result()
            progress(done,len(selected))
    for r in results: emit(r)

def main():
    level,families,bind,proxy,timeout,addr4,addr6,live=sys.argv[1:]
    fixture_path=os.environ.get('VPS_AUDIT_OFFLINE_FIXTURE')
    fixture=None
    if fixture_path:
        with open(fixture_path,encoding='utf-8') as fp: fixture=json.load(fp)
    def progress(done,total):
        if live=='1':
            width=8; fill=done*width//max(total,1)
            print('\r'+'█'*fill+'░'*(width-fill)+f' {done}/{total} · {done*100//max(total,1)}%',end='',file=sys.stderr,flush=True)
    run(int(level),[int(f) for f in families.split()],bind,proxy,int(timeout),{4:addr4,6:addr6},
        lambda r:print(json.dumps(r,ensure_ascii=False,separators=(',',':'))),progress,fixture)
    if live=='1': print('\r'+' '*45+'\r',end='',file=sys.stderr,flush=True)

if __name__=='__main__':
    main()
