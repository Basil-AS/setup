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
from dataclasses import dataclass, replace
from html.parser import HTMLParser
from urllib.parse import urlsplit, urlunsplit, parse_qs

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
            if tag not in ('area','base','br','col','embed','hr','img','input','link','meta','param','source','track','wbr'): self.footer_depth+=1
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
    follow: bool = True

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
   data='f.req='+json.dumps([[["K4WWud",json.dumps([[0],["en-US"]],separators=(',',':')),None,"generic"]]],separators=(',',':')),
   headers=('Content-Type: application/x-www-form-urlencoded',)),
 P('gemini','Gemini','html_alpha3','https://gemini.google.com/','regex',n=1,path=r',2,1,200,"([A-Z]{3})"'),
 P('google_terms','Google Terms','country_version','https://policies.google.com/terms?hl=en','terms','service_region',1),
 P('google_search','Google Search','homepage_footer','https://www.google.com/?hl=en','footer',n=2),
 P('google_search','Google Search','serp_ip_location','https://www.google.com/search?q=weather&hl=en&pws=0','serp',n=2),
 P('google_play','Google Play','footer','https://play.google.com/store','play',n=2),
 P('chatgpt','ChatGPT','bootstrap_region','https://ab.chatgpt.com/v1/initialize','json',n=1,path='derived_fields.country',data='{}',headers=('Content-Type: application/json','Statsig-Api-Key: client-zUdXdSTygXJdzoE0sWTkP8GKTVsUMF2IRM7ShVO2JAG')),
 P('chatgpt','ChatGPT','web','https://chatgpt.com/','http','availability',1),
 P('claude','Claude','bootstrap','https://claude.ai/api/bootstrap','json',n=1,path='statsig.user.country',headers=('Anthropic-Client-Platform: android','User-Agent: Claude com.anthropic.claude/1.261023.20 (Android 30) Claude/1.261023.20')),
 P('claude','Claude','web','https://claude.ai/','http','availability',1),
 P('netflix','Netflix','title_region','https://www.netflix.com/title/81280792','regex',path=r'"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Z]{2})"'),
 P('netflix','Netflix / Fast','client_location','https://api.fast.com/netflix/speedtest/v2?https=true&token=YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm&urlCount=1','json',path='client.location.country',n=1),
 P('spotify','Spotify','accounts_status','https://accounts.spotify.com/status','regex',path=r'"geoLocationCountryCode"\s*:\s*"([A-Z]{2})"',n=1),
 P('spotify','Spotify','signup_region','https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6','json',path='country',headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 # Public frontend application identifiers, not account/session credentials.
 P('twitch','Twitch','graphql_region','https://gql.twitch.tv/gql','json',path='0.data.requestInfo.countryCode',n=1,
   headers=('Content-Type: application/json','Client-Id: kimne78kx3ncx6brgo4mv6wki5h1ko'),
   data='[{"operationName":"VerifyEmail_CurrentUser","variables":{},"extensions":{"persistedQuery":{"version":1,"sha256Hash":"f9e7dcdf7e99c314c82d8f7f725fab5f99d1df3d7359b53c9ae122deec590198"}}}]'),
 P('reddit','Reddit','chat_widget','https://www.reddit.com/svc/shreddit/reddit-chat','regex',path=r'country="([A-Z]{2})"'),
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


# Only public, read-only provider metadata endpoints. Do not copy credential,
# device-registration, playback token or login attempts from upstream scripts.
# Alternate methods run independently even if a landing page has answered.
CATALOG += [
 P('abema','ABEMA','ip_check','https://api.abema.io/v1/ip/check?device=android','field',n=3,path='isoCountryCode'),
 P('dazn','DAZN','startup','https://startup.core.indazn.com/misl/v5/Startup','json',n=3,path='Region.GeolocatedCountry',
   data=json.dumps({'LandingPageKey':'generic','Languages':'en','Platform':'web','PlatformAttributes':{},'Manufacturer':'','PromoCode':'','Version':'2'}),
   headers=('Content-Type: application/json',)),
 P('sling','Sling TV','geo','https://p-geo.movetv.com/geo','json',n=3,path='country'),
 P('iqiyi','iQIYI','client_header','https://www.iq.com/','header',n=3,path=r'(?im)^x-custom-client-ip:[^\r\n]*:([A-Z]{2})\s*$'),
 P('catchplay','Catchplay+','geo','https://sunapi.catchplay.com/geo','field',n=3,path='isoCode'),
 P('hboasia','HBO GO Asia','geog','https://api2.hbogoasia.com/v1/geog','field',n=3,path='country'),
 P('francetv','France TV','edge_geo','https://geo-info.ftven.fr/ws/edgescape.json','json',n=3,path='reponse.geo_info.country_code'),
 P('tvb','TVBAnywhere','geoip','https://uapisfm.tvbanywhere.com.sg/geoip/check/platform/android','json',n=3,path='country'),
 P('sbs','SBS on Demand','network','https://www.sbs.com.au/api/v3/network','field',n=3,path='country_code'),
 P('crackle','Crackle','region_header','https://prod-api.crackle.com/appconfig','header',n=3,path=r'(?im)^x-crackle-region:\s*([A-Z]{2})\s*$'),
 P('nhk','NHK+','geoip','https://location-plus.nhk.jp/geoip/area.json','field',n=3,path='country_code'),
 P('bilibili','Bilibili','zone','https://api.bilibili.com/x/web-interface/zone','bilibili',n=3),
 P('fubo','Fubo','location','https://api.fubo.tv/v3/location','field',n=3,path='country_code2',headers=('Origin: https://www.fubo.tv','Referer: https://www.fubo.tv/')),
 P('rakuten','Rakuten TV','market','https://gizmo.rakuten.tv/v3/me/start?device_identifier=web','field',n=3,path='iso3166_code'),
 P('mytv','myTV SUPER','session_region','https://www.mytvsuper.com/api/auth/getSession/self/','field',n=3,path='country_code'),
 P('hotstar','JioHotstar','geo_cookie','https://www.hotstar.com/','cookie',n=3,path=r'(?im)^set-cookie:[^\r\n]*?\bgeo=([A-Z]{2})(?:[,;\s]|$)'),
 P('zee5','ZEE5','country_cookie','https://www.zee5.com/','cookie',n=3,path=r'(?im)^set-cookie:[^\r\n]*?\bcountry=([A-Z]{2})(?:[;,\s]|$)'),
 P('eurosport','Eurosport','country_cookie','https://www.eurosport.com/','cookie',n=3,path=r'(?im)^set-cookie:[^\r\n]*?\beurosport_country_code=([A-Z]{2})(?:[;,\s]|$)'),
 P('skyshowtime','SkyShowtime','active_territory','https://www.skyshowtime.com/','cookie',n=3,path=r'(?im)^set-cookie:[^\r\n]*?\bactiveTerritory=([A-Z]{2})(?:[;,\s]|$)'),
 P('discovery','Discovery+','territory','https://global-prod.disco-api.com/bootstrapInfo','field',n=3,path='mainTerritoryCode'),
 P('sonyliv','SonyLIV','user_location','https://apiv2.sonyliv.com/AGL/1.4/A/ENG/WEB/ALL/USER/ULD','field',n=3,path='country_code'),
 P('youtube_music','YouTube Music','page_region','https://music.youtube.com/','regex',path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('youtube_premium','YouTube Premium','page_region','https://www.youtube.com/premium','regex',path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('sora','Sora','web','https://sora.com/','http','availability',2),
 P('chatgpt','ChatGPT','edge_client_location','https://chatgpt.com/cdn-cgi/trace','regex','service_edge_geo',1,path=r'(?m)^loc=([A-Z]{2})$'),
 P('claude','Claude','edge_client_location','https://claude.ai/cdn-cgi/trace','regex','service_edge_geo',1,path=r'(?m)^loc=([A-Z]{2})$'),
 P('sora','Sora','edge_client_location','https://sora.com/cdn-cgi/trace','regex','service_edge_geo',2,path=r'(?m)^loc=([A-Z]{2})$'),
 P('chatgpt','ChatGPT','compliance','https://api.openai.com/compliance/cookie_requirements','http','availability',2),
 P('grok','Grok','web_region','https://grok.com/','response_region',n=2),
 P('claude','Claude','bootstrap_country','https://claude.ai/api/bootstrap','response_region',n=2,headers=('Anthropic-Client-Platform: android','User-Agent: Claude com.anthropic.claude/1.261023.20 (Android 30) Claude/1.261023.20')),
]
# Geographic breadth from the regional references; country parsing is attempted
# for each actual service response, not inferred from its brand, domain or market.
for s,l,u in [
 ('britbox','BritBox','https://www.britbox.com/'),('channel4','Channel 4','https://www.channel4.com/'),
 ('rai','RaiPlay','https://www.raiplay.it/'),('skygo','Sky Go','https://www.sky.com/watch/sky-go'),
 ('dmm','DMM TV','https://tv.dmm.com/'),('unext','U-NEXT','https://video.unext.jp/'),
 ('hulu_jp','Hulu Japan','https://www.hulu.jp/'),('radiko','Radiko','https://radiko.jp/'),
 ('wowow','WOWOW','https://www.wowow.co.jp/'),('fod','FOD','https://fod.fujitv.co.jp/'),
 ('lemino','Lemino','https://lemino.docomo.ne.jp/'),('kktv','KKTV','https://www.kktv.me/'),
 ('litv','LiTV','https://www.litv.tv/'),('hami','Hami Video','https://hamivideo.hinet.net/'),
 ('bahamut','Bahamut Anime','https://ani.gamer.com.tw/'),('linetv','LINE TV','https://www.linetv.tw/'),
 ('viutv','ViuTV','https://viu.tv/'),('nowe','Now E','https://www.nowe.com/'),
 ('naver','Naver TV','https://tv.naver.com/'),('soop','SOOP / Afreeca','https://www.sooplive.co.kr/'),
 ('kocowa','KOCOWA','https://www.kocowa.com/'),('watcha','Watcha','https://watcha.com/'),
 ('binge','Binge','https://binge.com.au/'),('abciview','ABC iview','https://iview.abc.net.au/'),
 ('7plus','7plus','https://7plus.com.au/'),('neon','Neon','https://www.neontv.co.nz/'),
 ('skynz','Sky NZ','https://www.sky.co.nz/'),('threenow','ThreeNow','https://www.threenow.co.nz/'),
 ('kayo','Kayo Sports','https://kayosports.com.au/'),('directvgo','DGO','https://www.directvgo.com/'),
 ('mewatch','meWATCH','https://www.mewatch.sg/'),('vidio','Vidio','https://www.vidio.com/'),
 ('trueid','TrueID','https://www.trueid.net/'),('aisplay','AIS PLAY','https://aisplay.ais.co.th/'),
 ('tv360','TV360','https://tv360.vn/'),('myvideo','MyVideo','https://www.myvideo.net.tw/'),
 ('viaplay','Viaplay','https://viaplay.com/'),('molotov','Molotov','https://www.molotov.tv/'),
 ('zdf','ZDF','https://www.zdf.de/'),('nlziet','NLZIET','https://www.nlziet.nl/'),
 ('videoland','Videoland','https://www.videoland.com/'),('npo','NPO Start','https://npo.nl/start'),
 ('movistar','Movistar Plus+','https://www.movistarplus.es/'),('tubi','Tubi','https://tubitv.com/'),
 ('pluto','Pluto TV','https://pluto.tv/'),('philo','Philo','https://www.philo.com/'),
 ('starz','Starz','https://www.starz.com/'),('shudder','Shudder','https://www.shudder.com/'),
 ('amcplus','AMC+','https://www.amcplus.com/'),('fox','FOX','https://www.fox.com/'),
 ('cbcg','CBC Gem','https://gem.cbc.ca/'),('acorn','Acorn TV','https://acorn.tv/'),
 ('dstv','DStv','https://www.dstv.com/'),('bein','beIN Sports','https://www.beinsports.com/'),
 ('setanta','Setanta Sports','https://setantasports.com/'),('nfl','NFL+','https://www.nfl.com/plus'),
 ('megogo','MEGOGO','https://megogo.net/'),('amediateka','Amediateka','https://www.amediateka.ru/'),
 ('yandex_music','Yandex Music','https://music.yandex.ru/'),('sound','Zvuk','https://zvuk.com/'),
 ('vk_music','VK Music','https://music.vk.com/'),('telegram','Telegram Web','https://web.telegram.org/'),
 ('discord','Discord','https://discord.com/'),('x','X','https://x.com/'),
 ('instagram','Instagram','https://www.instagram.com/'),('facebook','Facebook','https://www.facebook.com/'),
 ('threads','Threads','https://www.threads.net/'),('github','GitHub','https://github.com/'),
 ('google_drive','Google Drive','https://drive.google.com/'),('google_maps','Google Maps','https://maps.google.com/'),
 ('gmail','Gmail','https://mail.google.com/'),('google_news','Google News','https://news.google.com/'),
 ('google_shopping','Google Shopping','https://shopping.google.com/'),('google_translate','Google Translate','https://translate.google.com/'),
 ('huggingface','Hugging Face','https://huggingface.co/'),('poe','Poe','https://poe.com/'),
 ('meta_ai','Meta AI','https://www.meta.ai/'),('kimi','Kimi','https://www.kimi.com/'),
 ('qwen_web','Qwen Web','https://chat.qwen.ai/'),('glm','GLM','https://chat.z.ai/'),
 ('minimax','MiniMax','https://www.minimax.io/'),('doubao','Doubao','https://www.doubao.com/'),
]:
    CATALOG.append(P(s,l,'landing',u,'http','availability',3))

# Direct product metadata, not language selectors or third-party GeoIP.
CATALOG += [
 P('disney','Disney+','request_location','https://www.disneyplus.com/','response_region',n=2),
 P('disney','Disney+','market_redirect','https://www.disneyplus.com/','market_redirect','storefront_region',2,path=r'^/([a-z]{2})-([a-z]{2})(?:/|$)'),
 P('max','HBO Max','country_cookie','https://www.max.com/','cookie',n=2,follow=False,path=r'(?im)^set-cookie:[^\r\n]*?\bcountryCode=([A-Z]{2})(?:[;,\s]|$)'),
 P('max','HBO Max','country_cookie_new','https://www.hbomax.com/','cookie',n=2,follow=False,path=r'(?im)^set-cookie:[^\r\n]*?\bcountryCode=([A-Z]{2})(?:[;,\s]|$)'),
 P('max','HBO Max','market_redirect','https://www.hbomax.com/','market_redirect','storefront_region',2,path=r'^/([a-z]{2})/([a-z]{2})(?:/|$)'),
 P('paramount','Paramount+','market_redirect','https://www.paramountplus.com/','market_redirect','storefront_region',2,path=r'^/([a-z]{2})(?:/|$)'),
 P('spotify_signup','Spotify Signup','signup_region','https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6','json',path='country',headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 P('reddit_guest','Reddit Guest','chat_widget','https://www.reddit.com/svc/shreddit/reddit-chat','regex',path=r'country="([A-Z]{2})"'),
 P('youtube_premium','YouTube Premium','purchase_country','https://www.youtube.com/premium','regex',path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('youtube_music','YouTube Music','settings_country','https://music.youtube.com/','regex',path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('ookla','Ookla','client_config_xml','https://www.speedtest.net/speedtest-config.php','xml_client_country'),
 P('bing','Bing','redirect_market','https://www.bing.com/search?q=weather','bing_redirect'),
 P('playstation','PlayStation','store_country_cookie','https://store.playstation.com/','cookie',path=r'(?im)^set-cookie:[^\r\n]*?\bcountry=([A-Z]{2})(?:;|$)'),
 P('primevideo','Prime Video','current_country','https://www.primevideo.com/','field',path='currentCountryCode'),
 P('netflix','Netflix','request_country','https://www.netflix.com/','regex',path=r'"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Z]{2})"'),
 P('google_search','Google Search','search_context','https://www.google.com/search?q=weather&hl=en&pws=0','country_context',n=2),
 P('aistudio','Google AI Studio','request_context','https://aistudio.google.com/','country_context',n=2),
 P('notebooklm','NotebookLM','request_context','https://notebooklm.google.com/','country_context',n=2),
 P('google_search','Google Search','homepage_geo','https://www.google.com/','footer',n=2),
 P('sbs','SBS on Demand','network_context','https://www.sbs.com.au/api/v3/network?context=odwebsite','field',n=3,path='country_code'),
]
# An edge observation is not the application's region. Only accept genuine
# trace replies from the service's own host, with an IP and valid PoP marker.
# No other service or external GeoIP is used as a fallback.
known_edge={q.service for q in CATALOG if q.kind=='service_edge_geo'}
for q in tuple(CATALOG):
    if q.kind not in ('availability','service_region','storefront_region') or q.service in known_edge:
        continue
    # Prefer the user-facing/actual API host if present, not a secondary metadata host.
    primary=next((x for x in CATALOG if x.service==q.service and x.kind=='availability'),q)
    host=urlsplit(primary.url).hostname
    if not host or host.endswith(('.google.com','.youtube.com','.googleapis.com')): continue
    CATALOG.append(P(q.service,primary.label,'host_edge_trace','https://'+host+'/cdn-cgi/trace',
                     'trace_country','service_edge_geo',primary.level))
    known_edge.add(q.service)
# Always observe the AI API exits independently from the web endpoints, even
# if a service already returned its own country. No authorization required.
AI_EGRESS={'chatgpt','claude','sora','openai_api','anthropic_api','grok','grok_api'}
CATALOG=[replace(q,parser='trace_country',method='edge_client_location' if q.service in AI_EGRESS else q.method)
         if q.kind=='service_edge_geo' else q for q in CATALOG]

# Net.Coffee's public-facing score is an external IP reputation claim, not
# a platform country or a promise of account eligibility. On failure, query
# a separately identified provider, IPQuery, with its own risk scale.
def reputation_probe(addr,label,provider):
    if provider=='netcoffee':
        return P(provider,label,'explicit_ip','https://ip.net.coffee/api/iprisk/'+str(addr),'reputation','ip_reputation')
    if provider=='ipnet':
        return P(provider,label,'explicit_ip','https://ipnet.coffee/api/v1/ip/'+str(addr)+'?scenarios=claude,gpt,grok','reputation','ip_reputation')
    return P(provider,label,'explicit_ip','https://api.ipquery.io/'+str(addr),'reputation','ip_reputation')


# Response-derived region attempts use a single request for both observations.
# A generic language, storefront link, country catalogue, CDN PoP, ccTLD or
# location of another service is deliberately never accepted.
REGION_JSON_PATHS=('client.country','client.countryCode','client.country_code',
    'client.location.country','client.location.country_code','request.country','request.countryCode',
    'request.country_code','request.geolocation.country','geo.countryCode','geo.country_code',
    'geolocation.country','geolocation.countryCode','visitor.country','visitor.countryCode',
    'session.countryCode','session.location.countryCode','user.countryCode',
    'clientCountry','clientCountryCode','client_country','client_country_code','requestCountry',
    'requestCountryCode','request_country','request_country_code','currentRequestCountry','visitorCountry',
    'visitorCountryCode','visitor_country','userCountry','userCountryCode','ipCountry',
    'ipCountryCode','ip_country','ip_country_code','geoLocationCountryCode','geolocatedCountry',
    'GeolocatedCountry','currentLocationTerritory','extensions.sdk.session.location.countryCode','data.attributes.currentLocationTerritory')
REGION_CONTEXT_FIELDS=('clientCountry','clientCountryCode','client_country','client_country_code',
    'requestCountry','requestCountryCode','request_country','request_country_code',
    'visitorCountry','visitorCountryCode','visitor_country','ipCountry','ipCountryCode',
    'ip_country','ip_country_code','geoLocationCountryCode','geolocatedCountry',
    'GeolocatedCountry','currentLocationTerritory')
REGION_HEADERS=('x-client-country','x-client-country-code','x-visitor-country',
    'x-visitor-country-code','x-request-country','x-request-country-code','x-ip-country','x-ip-country-code')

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
 ('ripe','RIPE registry','https://rdap.db.ripe.net/ip/{ip}','country'),
 ('ipbase','IPbase','https://api.ipbase.com/v2/info?ip={ip}','data.location.country.alpha2'),
 ('rdap','RDAP registry','https://rdap.org/ip/{ip}','country'),
]

def extract(p,body,headers,effective=None):
    val=city=node=None
    obj=decode(body)
    if p.parser=='json':
        val=at(obj,p.path)
        if p.kind in ('geoip','registry') and isinstance(obj,dict) and (obj.get('success') is False or obj.get('error')): return None,None,None
        if p.service=='ipapi_is':
            val=val or at(obj,'location.country_code')
        if p.service=='claude':
            val=val or at(obj,'country') or at(obj,'region.country')
        city=at(obj,'city') or at(obj,'location.city')
    elif p.parser=='country_context':
        values=[]
        for key in ('requestCountry','clientCountry','geoCountryCode','ipCountryCode','visitorCountry'):
            values+=re.findall(r'"'+key+r'"\s*:\s*"([A-Z]{2,3})"',body)
        vals={country(v) for v in values if country(v)}
        val=next(iter(vals)) if len(vals)==1 else None
    elif p.parser=='field':
        # A provider-specific documented key, reject disagreements anywhere.
        val=match(r'"'+re.escape(p.path)+r'"\s*:\s*"([^"]{1,80})"',body)
    elif p.parser=='header':
        val=match(p.path,headers)
    elif p.parser=='bilibili':
        val={86:'CN',886:'TW',852:'HK',853:'MO'}.get(at(obj,'data.country_code'))
        if not val:
            val=at(obj,'data.country')
            val={'中国':'CN','中国大陆':'CN','中国台湾':'TW','中国香港':'HK','中国澳门':'MO'}.get(val,val)
    elif p.parser=='response_region':
        values=[]
        for path in REGION_JSON_PATHS:
            v=at(obj,path)
            if isinstance(v,dict): v=v.get('id') or v.get('code')
            values.append(v)
        for key in REGION_CONTEXT_FIELDS:
            values.extend(re.findall(r'"'+re.escape(key)+r'"\s*:\s*"([^"]{1,80})"',body))
        for key in REGION_HEADERS:
            values.extend(re.findall(r'(?im)^'+re.escape(key)+r':\s*([^\r\n]+)',headers))
        codes={country(x) for x in values if country(x)}
        val=next(iter(codes)) if len(codes)==1 else None
    elif p.parser=='regex':
        val=match(p.path,body)
    elif p.parser=='cookie':
        val=match(p.path,headers)
    elif p.parser=='plain':
        val=body.strip()
    elif p.parser=='rpc':
        locations=set()
        for line in body.splitlines():
            if 'K4WWud' not in line: continue
            rows=decode(line)
            if not isinstance(rows,list): continue
            for row in rows:
                if isinstance(row,list) and len(row)>2 and row[1]=='K4WWud':
                    loc=at(decode(row[2]),'0.0')
                    if isinstance(loc,str):
                        bits=loc.rsplit(',',1)
                        locations.add((country(bits[-1]),bits[0].strip() if len(bits)>1 else None))
        locations={x for x in locations if x[0]}
        if len(locations)==1: val,city=next(iter(locations))
    elif p.parser in ('accounts','footer','terms','serp','play'):
        page=Page(); page.feed(body)
        txt=' '.join(' '.join(page.text).split())
        if p.parser=='accounts':
            vals={country(v) for v in page.regions if country(v)}
            val=next(iter(vals)) if len(vals)==1 else None
        elif p.parser=='footer':
            val=' '.join(' '.join(page.footer).split())
            if not country(val):
                val=match(r'<(?:div|span)[^>]*class=["\'][^"\']*\buU7dJb\b[^"\']*["\'][^>]*>\s*([^<>]+)',body)

        elif p.parser=='terms':
            # Google may split the label and country into separate HTML nodes.
            candidates=set()
            for near in re.split(r'Country version:\s*',txt,flags=re.I)[1:]:
                direct=country(near.strip())
                if direct: candidates.add(direct); continue
                names=[token for token in COUNTRIES if len(token)>3 and
                       (near.casefold()==token or near.casefold().startswith(token+' '))]
                if names: candidates.add(COUNTRIES[max(names,key=len)])
                else:
                    first=near.split(' ',1)[0].strip()
                    if country(first): candidates.add(country(first))
            val=next(iter(candidates)) if len(candidates)==1 else None
        elif p.parser=='serp':
            # Only explicit attribution, never locale or language.
            loc=match(r'([^<>]{1,100})</[^>]+>\s*[^<]{0,20}<[^>]+>\s*From your internet address',body)
            if not loc:
                parts=[' '.join(x.split()) for x in page.text if x.strip()]
                for i,x in enumerate(parts):
                    if x.casefold()=='from your internet address' and i:
                        candidate=parts[i-1].strip()
                        if country(candidate.rsplit(',',1)[-1]): loc=candidate
            if loc:
                bits=loc.rsplit(',',1); val=bits[-1]; city=bits[0] if len(bits)>1 else None
        elif p.parser=='play': val=match(r'<div class="yVZQTb">([^<(]+)',body)
    elif p.parser=='xml_client_country':
        import xml.etree.ElementTree as ET
        try:
            root=ET.fromstring(body)
            client=root.find('.//client')
            if client is not None: val=client.get('country')
        except ET.ParseError: pass
    elif p.parser=='market_redirect':
        dest=urlsplit(effective or '')
        origin=urlsplit(p.url)
        if dest.hostname==origin.hostname and dest.path!=origin.path:
            m=re.match(p.path,dest.path,re.I)
            if m: val=m.group(2) if p.service=='disney' else m.group(1)
    elif p.parser=='bing_redirect':
        if urlsplit(effective or '').hostname=='cn.bing.com': val='CN'
    elif p.parser=='trace_country':
        if urlsplit(effective or p.url).hostname==urlsplit(p.url).hostname:
            ip=match(r'(?m)^ip=([^\r\n]+)\r?$',body)
            pop=match(r'(?m)^colo=([A-Z]{3})\r?$',body)
            try:
                ipaddress.ip_address(ip)
                if pop: val=match(r'(?m)^loc=([A-Z]{2})\r?$',body)
            except (TypeError,ValueError): pass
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

CHALLENGE=('cf_chl_opt','cf-browser-verification','<title>just a moment','unusual traffic from your computer network','blocked by network security','id="captcha-form"')
BLOCK=('unsupported_country_region_territory','country, region, or territory not supported',
       'not available in your country','not available in your region','not offered in your country',
       'not available in your area','forbidden location','user location is not supported','location is not supported')

def classify(p,family,code,body,headers,error=None,ms=None,effective=None,proxy=False,transport='native'):
    r=dict(service=p.service,label=p.label,method=p.method,kind=p.kind,source=p.url,http_method='POST' if p.data else 'GET',
           country=None,city=None,node=None,ip_version=family,family='IPv'+str(family),http_status=code,
           latency_ms=ms,status='unknown',error=error,parser_version='5',effective_url=effective,
           family_verified=not proxy,transport_family=family,signal_scope=('service_edge_client_location' if p.kind=='service_edge_geo' else 'storefront_redirect_market' if p.kind=='storefront_region' else 'edge' if p.kind=='cdn' else ('explicit_ip_database' if p.method=='explicit_ip' else 'provider_observed_location') if p.kind=='geoip' else 'registration' if p.kind=='registry' else 'observed_exit' if p.kind=='egress' else 'http_only' if p.kind=='availability' else 'service_signaled_region'),transport=transport,checked_at_utc=dt.datetime.now(dt.timezone.utc).isoformat())
    # Redirect query strings can contain ephemeral identifiers; export only origin/path.
    if effective:
        u=urlsplit(effective)
        r['effective_url']=urlunsplit((u.scheme,u.netloc,u.path,'',''))
    obj=decode(body)
    observed=at(obj,'ip') or at(obj,'query') or at(obj,'client.ip') or at(obj,'location.ip')
    if p.service.startswith('cloudflare_') or p.kind=='service_edge_geo':
        observed=match(r'(?m)^ip=([^\r\n]+)\r?$',body)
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
    if effective and urlsplit(effective).hostname in ('consent.google.com','consent.youtube.com'):
        r['error']='consent_required'; return r
    if p.kind=='egress':
        if code==200 and r['observed_ip']:
            observed_family=ipaddress.ip_address(r['observed_ip']).version
            r.update(status='ip_observed',error=None,family_verified=observed_family==family)
        else: r['error']='observed_ip_unavailable'
        return r
    # Keep provider flags independent of the region and numeric reputation score.
    if code==200 and isinstance(obj,dict) and obj.get('success') is not False and not obj.get('error'):
        traits={}
        if p.service=='ipapi_is':
            traits={name:obj[key] for name,key in (
                ('hosting','is_datacenter'),('vpn','is_vpn'),('proxy','is_proxy'),
                ('tor','is_tor'),('abuser','is_abuser'),('mobile','is_mobile'))
                if type(obj.get(key)) is bool}
        elif p.service=='ipquery':
            traits={name:at(obj,'risk.'+key) for name,key in (
                ('hosting','is_datacenter'),('vpn','is_vpn'),('proxy','is_proxy'),
                ('tor','is_tor'),('abuser','is_abuser'))
                if type(at(obj,'risk.'+key)) is bool}
        if traits: r['ip_traits']=traits
    if p.kind=='ip_reputation':
        # No generic HTML or unvalidated values become a numeric score.
        if code!=200 or not isinstance(obj,dict) or obj.get('success') is False or obj.get('error'):
            r['error']='http_'+str(code) if code!=200 else 'reputation_unavailable';return r
        score=at(obj,'trustScore') if p.service=='netcoffee' else at(obj,'score') if p.service=='ipnet' else at(obj,'risk.risk_score')
        if type(score) not in (int,float) or not 0<=score<=100:
            r['error']='reputation_score_unavailable';return r
        r.update(status='reputation_observed',error=None,reputation_score=score,
                 score_direction='higher_risk' if p.service=='ipquery' else 'higher_trust',
                 trust_score=100-score if p.service=='ipquery' else score,
                 reputation_complete=at(obj,'data_complete') if p.service=='ipnet' else None,
                 reputation_flags={k:v for k,v in (at(obj,'risk' if p.service=='ipquery' else 'flags') or {}).items() if type(v) is bool} if isinstance(at(obj,'risk' if p.service=='ipquery' else 'flags'),dict) else {},
                 reputation_scenarios={k:v.get('verdict') for k,v in (at(obj,'scenarios') or {}).items() if isinstance(v,dict) and isinstance(v.get('verdict'),str)} if isinstance(at(obj,'scenarios'),dict) else {},
                 reputation_type=at(obj,'type') if isinstance(at(obj,'type'),str) else None,
                 signal_scope='third_party_ip_reputation',country=None)
        return r
    if p.kind=='availability':
        dest=urlsplit(effective or '')
        path=dest.path.casefold()
        if p.service=='notebooklm' and 'unsupported' in parse_qs(dest.query).get('location',[]):
            r.update(status='region_rejected',error='restriction_redirect');return r
        if p.service in ('notebooklm','aistudio') and dest.hostname=='accounts.google.com':
            r.update(status='auth_required',error='sign_in_required');return r
        if any(x in path for x in ('/servicerestricted','/unavailable','/geo-blocked','/region-restricted','/unsupported-country','/unsupported_country')):
            r.update(status='region_rejected',error='restriction_redirect'); return r
        if any(x in lower for x in BLOCK): r.update(status='region_rejected',error='explicit_region_message')
        elif code==401: r.update(status='auth_required',error='credentials_not_supplied')
        elif code and 200<=code<300: r.update(status='http_reachable',error='account_or_playback_not_verified')
        else: r['error']='http_'+str(code)
        return r
    if code in (401,403,429) or not code or not (200<=code<300 or (p.service=='reddit' and code==404) or (not p.follow and p.parser=='cookie' and 300<=code<400)):
        r['error']='http_'+str(code); return r
    if p.parser in ('response_region','country_context') and effective:
        original=urlsplit(p.url).hostname or ''
        final=urlsplit(effective).hostname or ''
        # Only the exact host or a direct www/non-www counterpart.
        if re.sub(r'^www\.', '',original)!=re.sub(r'^www\.', '',final):
            r['error']='cross_origin_redirect'; return r
    try: c,city,node=extract(p,body,headers,effective)
    except (ValueError,TypeError,AttributeError,IndexError): c=city=node=None
    if p.kind=='service_edge_geo' and r['observed_ip']:
        r['family_verified']=ipaddress.ip_address(r['observed_ip']).version==family
        if not proxy and not r['family_verified']:
            r['error']='observed_family_mismatch';return r
    if c or node:
        r.update(country=c,city=city,node=node,status='marker_observed',error=None)
    else: r['error']='marker_unavailable'
    return r

class NativeHTTP:
    """libcurl easy API. Each request starts with a fresh handle, no cookie jar."""
    def __init__(self,ca_file=None):
        self.ca_file=ca_file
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
            if len(body)+count>12_000_000: return 0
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
                        (99,1),(155,timeout*1000),(156,min(7,timeout)*1000),(52,int(p.follow)),(68,4),
                        (181,2),(182,2),(10018,'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0'),(10102,''),(20011,on_body),(20079,on_header)]:
                opt(k,v)
            if self.ca_file: opt(10065,self.ca_file)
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

def execute(p,family,http,bind='',proxy='',timeout=8,fixture=None,allow_db_v4=False):
    transport_family=family
    if fixture is not None:
        data=fixture.get(p.service+'/'+p.method+'/'+str(family),fixture.get(p.service+'/'+p.method,{}))
        args=(data.get('code'),data.get('body',''),data.get('headers',''),data.get('error','fixture_missing' if not data else None),0,data.get('effective_url',p.url))
    elif http is None:
        args=(None,'','','libcurl_unavailable',None,None)
    else:
        args=http.request(p,family,bind,proxy,timeout)
        # Some databases accept an explicitly named IPv6 target but only
        # expose IPv4 transport. Never use this fallback for service probes.
        if (p.method=='explicit_ip' and family==6 and (not bind or allow_db_v4) and not proxy and args[3]):
            args=http.request(p,4,'','',timeout)
            transport_family=4
    opts=dict(proxy=bool(proxy),transport='fixture' if fixture is not None else 'native')
    primary=classify(p,family,*args,**opts)
    primary['transport_family']=transport_family
    if transport_family!=family: primary['family_verified']=False
    if p.kind=='availability':
        regional=replace(p,kind='service_region',method=p.method+'_region',parser='response_region')
        return [primary,classify(regional,family,*args,**opts)]
    return [primary]

def run(level,families,bind,proxy,timeout,addresses,emit,progress=lambda done,total:None,fixture=None,bind6=''):
    selected=[(p,f) for p in CATALOG if p.level<=level for f in families]
    egress=[(p,f) for p,f in selected if p.kind=='egress']
    remaining=[(p,f) for p,f in selected if p.kind!='egress' and p.method!='host_edge_trace']
    fallbacks=[(p,f) for p,f in selected if p.method=='host_edge_trace']
    try: http=NativeHTTP() if fixture is None else None
    except (OSError,RuntimeError): http=None

    def safe_execute(p,f):
        try:
            chosen_bind=bind or (bind6 if f==6 and not proxy else '')
            if f==6 and p.service=='ipinfo_exit':
                p=replace(p,url='https://v6.ipinfo.io/json')
            records=execute(p,f,http,chosen_bind,proxy,timeout,fixture,allow_db_v4=bool(bind6 and not bind))
            for r in records:
                r['source_bind']=chosen_bind or None if r['transport_family']==f else None
                if r['transport_family']!=f: r['requested_source_bind']=chosen_bind or None
            return records
        except Exception:
            records=execute(p,f,None,bind,proxy,timeout,fixture={})
            for r in records: r.update(error='probe_internal_error',transport='native' if fixture is None else 'fixture')
            return records

    # Discover observed exits first, including disagreement between providers.
    # Limit explicit database lookups to two distinct addresses per family.
    with ThreadPoolExecutor(max_workers=8) as pool:
        initial=list(pool.map(lambda job:safe_execute(*job),egress))
        if level>=2 and not proxy:
            for f in families:
                candidates=[addresses.get(f,'')]+[r['observed_ip'] for group in initial for r in group
                    if r['ip_version']==f and r['status']=='ip_observed' and r['family_verified']]
                valid=[]
                for candidate in candidates:
                    try:addr=ipaddress.ip_address(candidate)
                    except (ValueError,TypeError):continue
                    if addr.version==f and addr not in valid:valid.append(addr)
                for addr in valid[:2]:
                    for s,l,u,path in GEO:
                        label=l+(' · '+str(addr) if len(valid)>1 else '')
                        p=P(s,label,'explicit_ip',u.format(ip=addr),'json','registry' if s in ('ripe','rdap') else 'geoip',path=path)
                        remaining.append((p,f))
        total=len(egress)+len(remaining)+len(fallbacks)
        progress(len(egress),total)
        results=[None]*len(remaining)
        pending={pool.submit(safe_execute,p,f):i for i,(p,f) in enumerate(remaining)}
        for done,job in enumerate(as_completed(pending),len(egress)+1):
            results[pending[job]]=job.result()
            progress(done,total)
        own={(r['service'],r['ip_version']) for group in results for r in group
             if r['kind']=='service_region' and r['country']}
        responding={(r['service'],r['ip_version']) for group in results for r in group
             if r['http_status']}
        edge_pending={}
        edge_results=[None]*len(fallbacks)
        completed=len(egress)+len(remaining)
        for i,(p,f) in enumerate(fallbacks):
            if (p.service,f) in own or (p.service,f) not in responding:
                why='own_region_observed' if (p.service,f) in own else 'service_no_http_response'
                edge_results[i]=[classify(p,f,None,'','',error=why,proxy=bool(proxy),transport='fixture' if fixture is not None else 'native')]
                edge_results[i][0]['source_bind']=bind or (bind6 if f==6 and not proxy else None)
                completed+=1
                continue
            edge_pending[pool.submit(safe_execute,p,f)]=i
        progress(completed,total)
        for done,job in enumerate(as_completed(edge_pending),completed+1):
            edge_results[edge_pending[job]]=job.result()
            progress(done,total)
        # Rate each observed AI or general egress once, without attributing
        # a general exit to a service that did not report it.
        intelligence=[]
        if level>=1:
            exits={}
            for group in results+edge_results:
                for r in group:
                    if (r['service'] in AI_EGRESS and r['kind']=='service_edge_geo'
                        and r['status']=='marker_observed' and r['observed_ip'] and r['family_verified']):
                        addr=ipaddress.ip_address(r['observed_ip'])
                        if addr.is_global:
                            exits.setdefault((r['ip_version'],addr),set()).add(r['label'])
            for group in initial:
                for r in group:
                    if r['status']=='ip_observed' and r['observed_ip'] and r['family_verified']:
                        addr=ipaddress.ip_address(r['observed_ip'])
                        if addr.is_global: exits.setdefault((r['ip_version'],addr),set())
            if not proxy and fixture is None:
                for family in families:
                    try:addr=ipaddress.ip_address(addresses.get(family,''))
                    except (ValueError,TypeError):continue
                    if addr.version==family and addr.is_global:exits.setdefault((family,addr),set())
            def rate(addr,labels,family):
                records=[]
                for provider,title in (('netcoffee','Net.Coffee'),('ipnet','ipnet.coffee'),('ipquery','IPQuery')):
                    group=safe_execute(reputation_probe(addr,str(addr)+' · '+title,provider),family)
                    for r in group:r['ai_services']=sorted(labels)
                    records.extend(group)
                    if any(r['status']=='reputation_observed' for r in group): break
                return records
            jobs=[]
            for family in families:
                targets=[(addr,labels) for (f,addr),labels in exits.items() if f==family][:(1 if level==1 else 4)]
                jobs.extend(pool.submit(rate,addr,labels,family) for addr,labels in targets)
            for job in as_completed(jobs):intelligence.extend(job.result())
    for records in initial+results+edge_results:
        for r in records:emit(r)
    for r in intelligence:emit(r)

def main():
    level,families,bind,proxy,timeout,addr4,addr6,live,*extra=sys.argv[1:]
    fixture_path=os.environ.get('VPS_AUDIT_OFFLINE_FIXTURE')
    fixture=None
    if fixture_path:
        with open(fixture_path,encoding='utf-8') as fp: fixture=json.load(fp)
    def progress(done,total):
        if live=='1':
            width=8; fill=done*width//max(total,1)
            print('\r'+'█'*fill+'░'*(width-fill)+f' {done}/{total} · {done*100//max(total,1)}%',end='',file=sys.stderr,flush=True)
    run(int(level),[int(f) for f in families.split()],bind,proxy,int(timeout),{4:addr4,6:addr6},
        lambda r:print(json.dumps(r,ensure_ascii=False,separators=(',',':'))),progress,fixture,bind6=extra[0] if extra else '')
    if live=='1': print('\r'+' '*45+'\r',end='',file=sys.stderr,flush=True)

if __name__=='__main__':
    main()
