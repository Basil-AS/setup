"""Independent, unauthenticated service observations; no remote code execution."""
import ctypes as C
import ctypes.util
import datetime as dt
import ipaddress
import json
import os
import re
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass, replace
from html.parser import HTMLParser
from urllib.parse import urlsplit, urlunsplit, parse_qs

# Generated ISO 3166-1 pairs and English names, not a GeoIP database.
ISO_DATA = [('AW', 'ABW', 'Aruba'), ('AF', 'AFG', 'Afghanistan', 'Islamic Republic of Afghanistan'), ('AO', 'AGO', 'Angola', 'Republic of Angola'), ('AI', 'AIA', 'Anguilla'), ('AX', 'ALA', 'Åland Islands'), ('AL', 'ALB', 'Albania', 'Republic of Albania'), ('AD', 'AND', 'Andorra', 'Principality of Andorra'), ('AE', 'ARE', 'United Arab Emirates'), ('AR', 'ARG', 'Argentina', 'Argentine Republic'), ('AM', 'ARM', 'Armenia', 'Republic of Armenia'), ('AS', 'ASM', 'American Samoa'), ('AQ', 'ATA', 'Antarctica'), ('TF', 'ATF', 'French Southern Territories'), ('AG', 'ATG', 'Antigua and Barbuda'), ('AU', 'AUS', 'Australia'), ('AT', 'AUT', 'Austria', 'Republic of Austria'), ('AZ', 'AZE', 'Azerbaijan', 'Republic of Azerbaijan'), ('BI', 'BDI', 'Burundi', 'Republic of Burundi'), ('BE', 'BEL', 'Belgium', 'Kingdom of Belgium'), ('BJ', 'BEN', 'Benin', 'Republic of Benin'), ('BQ', 'BES', 'Bonaire, Sint Eustatius and Saba'), ('BF', 'BFA', 'Burkina Faso'), ('BD', 'BGD', 'Bangladesh', "People's Republic of Bangladesh"), ('BG', 'BGR', 'Bulgaria', 'Republic of Bulgaria'), ('BH', 'BHR', 'Bahrain', 'Kingdom of Bahrain'), ('BS', 'BHS', 'Bahamas', 'Commonwealth of the Bahamas'), ('BA', 'BIH', 'Bosnia and Herzegovina', 'Republic of Bosnia and Herzegovina'), ('BL', 'BLM', 'Saint Barthélemy'), ('BY', 'BLR', 'Belarus', 'Republic of Belarus'), ('BZ', 'BLZ', 'Belize'), ('BM', 'BMU', 'Bermuda'), ('BO', 'BOL', 'Bolivia, Plurinational State of', 'Bolivia', 'Plurinational State of Bolivia'), ('BR', 'BRA', 'Brazil', 'Federative Republic of Brazil'), ('BB', 'BRB', 'Barbados'), ('BN', 'BRN', 'Brunei Darussalam'), ('BT', 'BTN', 'Bhutan', 'Kingdom of Bhutan'), ('BV', 'BVT', 'Bouvet Island'), ('BW', 'BWA', 'Botswana', 'Republic of Botswana'), ('CF', 'CAF', 'Central African Republic'), ('CA', 'CAN', 'Canada'), ('CC', 'CCK', 'Cocos (Keeling) Islands'), ('CH', 'CHE', 'Switzerland', 'Swiss Confederation'), ('CL', 'CHL', 'Chile', 'Republic of Chile'), ('CN', 'CHN', 'China', "People's Republic of China"), ('CI', 'CIV', "Côte d'Ivoire", "Republic of Côte d'Ivoire"), ('CM', 'CMR', 'Cameroon', 'Republic of Cameroon'), ('CD', 'COD', 'Congo, The Democratic Republic of the'), ('CG', 'COG', 'Congo', 'Republic of the Congo'), ('CK', 'COK', 'Cook Islands'), ('CO', 'COL', 'Colombia', 'Republic of Colombia'), ('KM', 'COM', 'Comoros', 'Union of the Comoros'), ('CV', 'CPV', 'Cabo Verde', 'Republic of Cabo Verde'), ('CR', 'CRI', 'Costa Rica', 'Republic of Costa Rica'), ('CU', 'CUB', 'Cuba', 'Republic of Cuba'), ('CW', 'CUW', 'Curaçao'), ('CX', 'CXR', 'Christmas Island'), ('KY', 'CYM', 'Cayman Islands'), ('CY', 'CYP', 'Cyprus', 'Republic of Cyprus'), ('CZ', 'CZE', 'Czechia', 'Czech Republic'), ('DE', 'DEU', 'Germany', 'Federal Republic of Germany'), ('DJ', 'DJI', 'Djibouti', 'Republic of Djibouti'), ('DM', 'DMA', 'Dominica', 'Commonwealth of Dominica'), ('DK', 'DNK', 'Denmark', 'Kingdom of Denmark'), ('DO', 'DOM', 'Dominican Republic'), ('DZ', 'DZA', 'Algeria', "People's Democratic Republic of Algeria"), ('EC', 'ECU', 'Ecuador', 'Republic of Ecuador'), ('EG', 'EGY', 'Egypt', 'Arab Republic of Egypt'), ('ER', 'ERI', 'Eritrea', 'the State of Eritrea'), ('EH', 'ESH', 'Western Sahara'), ('ES', 'ESP', 'Spain', 'Kingdom of Spain'), ('EE', 'EST', 'Estonia', 'Republic of Estonia'), ('ET', 'ETH', 'Ethiopia', 'Federal Democratic Republic of Ethiopia'), ('FI', 'FIN', 'Finland', 'Republic of Finland'), ('FJ', 'FJI', 'Fiji', 'Republic of Fiji'), ('FK', 'FLK', 'Falkland Islands (Malvinas)'), ('FR', 'FRA', 'France', 'French Republic'), ('FO', 'FRO', 'Faroe Islands'), ('FM', 'FSM', 'Micronesia, Federated States of', 'Federated States of Micronesia'), ('GA', 'GAB', 'Gabon', 'Gabonese Republic'), ('GB', 'GBR', 'United Kingdom', 'United Kingdom of Great Britain and Northern Ireland'), ('GE', 'GEO', 'Georgia'), ('GG', 'GGY', 'Guernsey'), ('GH', 'GHA', 'Ghana', 'Republic of Ghana'), ('GI', 'GIB', 'Gibraltar'), ('GN', 'GIN', 'Guinea', 'Republic of Guinea'), ('GP', 'GLP', 'Guadeloupe'), ('GM', 'GMB', 'Gambia', 'Republic of the Gambia'), ('GW', 'GNB', 'Guinea-Bissau', 'Republic of Guinea-Bissau'), ('GQ', 'GNQ', 'Equatorial Guinea', 'Republic of Equatorial Guinea'), ('GR', 'GRC', 'Greece', 'Hellenic Republic'), ('GD', 'GRD', 'Grenada'), ('GL', 'GRL', 'Greenland'), ('GT', 'GTM', 'Guatemala', 'Republic of Guatemala'), ('GF', 'GUF', 'French Guiana'), ('GU', 'GUM', 'Guam'), ('GY', 'GUY', 'Guyana', 'Republic of Guyana'), ('HK', 'HKG', 'Hong Kong', 'Hong Kong Special Administrative Region of China'), ('HM', 'HMD', 'Heard Island and McDonald Islands'), ('HN', 'HND', 'Honduras', 'Republic of Honduras'), ('HR', 'HRV', 'Croatia', 'Republic of Croatia'), ('HT', 'HTI', 'Haiti', 'Republic of Haiti'), ('HU', 'HUN', 'Hungary'), ('ID', 'IDN', 'Indonesia', 'Republic of Indonesia'), ('IM', 'IMN', 'Isle of Man'), ('IN', 'IND', 'India', 'Republic of India'), ('IO', 'IOT', 'British Indian Ocean Territory'), ('IE', 'IRL', 'Ireland'), ('IR', 'IRN', 'Iran, Islamic Republic of', 'Iran', 'Islamic Republic of Iran'), ('IQ', 'IRQ', 'Iraq', 'Republic of Iraq'), ('IS', 'ISL', 'Iceland', 'Republic of Iceland'), ('IL', 'ISR', 'Israel', 'State of Israel'), ('IT', 'ITA', 'Italy', 'Italian Republic'), ('JM', 'JAM', 'Jamaica'), ('JE', 'JEY', 'Jersey'), ('JO', 'JOR', 'Jordan', 'Hashemite Kingdom of Jordan'), ('JP', 'JPN', 'Japan'), ('KZ', 'KAZ', 'Kazakhstan', 'Republic of Kazakhstan'), ('KE', 'KEN', 'Kenya', 'Republic of Kenya'), ('KG', 'KGZ', 'Kyrgyzstan', 'Kyrgyz Republic'), ('KH', 'KHM', 'Cambodia', 'Kingdom of Cambodia'), ('KI', 'KIR', 'Kiribati', 'Republic of Kiribati'), ('KN', 'KNA', 'Saint Kitts and Nevis'), ('KR', 'KOR', 'Korea, Republic of', 'South Korea'), ('KW', 'KWT', 'Kuwait', 'State of Kuwait'), ('LA', 'LAO', "Lao People's Democratic Republic", 'Laos'), ('LB', 'LBN', 'Lebanon', 'Lebanese Republic'), ('LR', 'LBR', 'Liberia', 'Republic of Liberia'), ('LY', 'LBY', 'Libya'), ('LC', 'LCA', 'Saint Lucia'), ('LI', 'LIE', 'Liechtenstein', 'Principality of Liechtenstein'), ('LK', 'LKA', 'Sri Lanka', 'Democratic Socialist Republic of Sri Lanka'), ('LS', 'LSO', 'Lesotho', 'Kingdom of Lesotho'), ('LT', 'LTU', 'Lithuania', 'Republic of Lithuania'), ('LU', 'LUX', 'Luxembourg', 'Grand Duchy of Luxembourg'), ('LV', 'LVA', 'Latvia', 'Republic of Latvia'), ('MO', 'MAC', 'Macao', 'Macao Special Administrative Region of China'), ('MF', 'MAF', 'Saint Martin (French part)'), ('MA', 'MAR', 'Morocco', 'Kingdom of Morocco'), ('MC', 'MCO', 'Monaco', 'Principality of Monaco'), ('MD', 'MDA', 'Moldova, Republic of', 'Moldova', 'Republic of Moldova'), ('MG', 'MDG', 'Madagascar', 'Republic of Madagascar'), ('MV', 'MDV', 'Maldives', 'Republic of Maldives'), ('MX', 'MEX', 'Mexico', 'United Mexican States'), ('MH', 'MHL', 'Marshall Islands', 'Republic of the Marshall Islands'), ('MK', 'MKD', 'North Macedonia', 'Republic of North Macedonia'), ('ML', 'MLI', 'Mali', 'Republic of Mali'), ('MT', 'MLT', 'Malta', 'Republic of Malta'), ('MM', 'MMR', 'Myanmar', 'Republic of Myanmar'), ('ME', 'MNE', 'Montenegro'), ('MN', 'MNG', 'Mongolia'), ('MP', 'MNP', 'Northern Mariana Islands', 'Commonwealth of the Northern Mariana Islands'), ('MZ', 'MOZ', 'Mozambique', 'Republic of Mozambique'), ('MR', 'MRT', 'Mauritania', 'Islamic Republic of Mauritania'), ('MS', 'MSR', 'Montserrat'), ('MQ', 'MTQ', 'Martinique'), ('MU', 'MUS', 'Mauritius', 'Republic of Mauritius'), ('MW', 'MWI', 'Malawi', 'Republic of Malawi'), ('MY', 'MYS', 'Malaysia'), ('YT', 'MYT', 'Mayotte'), ('NA', 'NAM', 'Namibia', 'Republic of Namibia'), ('NC', 'NCL', 'New Caledonia'), ('NE', 'NER', 'Niger', 'Republic of the Niger'), ('NF', 'NFK', 'Norfolk Island'), ('NG', 'NGA', 'Nigeria', 'Federal Republic of Nigeria'), ('NI', 'NIC', 'Nicaragua', 'Republic of Nicaragua'), ('NU', 'NIU', 'Niue'), ('NL', 'NLD', 'Netherlands', 'Kingdom of the Netherlands'), ('NO', 'NOR', 'Norway', 'Kingdom of Norway'), ('NP', 'NPL', 'Nepal', 'Federal Democratic Republic of Nepal'), ('NR', 'NRU', 'Nauru', 'Republic of Nauru'), ('NZ', 'NZL', 'New Zealand'), ('OM', 'OMN', 'Oman', 'Sultanate of Oman'), ('PK', 'PAK', 'Pakistan', 'Islamic Republic of Pakistan'), ('PA', 'PAN', 'Panama', 'Republic of Panama'), ('PN', 'PCN', 'Pitcairn'), ('PE', 'PER', 'Peru', 'Republic of Peru'), ('PH', 'PHL', 'Philippines', 'Republic of the Philippines'), ('PW', 'PLW', 'Palau', 'Republic of Palau'), ('PG', 'PNG', 'Papua New Guinea', 'Independent State of Papua New Guinea'), ('PL', 'POL', 'Poland', 'Republic of Poland'), ('PR', 'PRI', 'Puerto Rico'), ('KP', 'PRK', "Korea, Democratic People's Republic of", 'North Korea', "Democratic People's Republic of Korea"), ('PT', 'PRT', 'Portugal', 'Portuguese Republic'), ('PY', 'PRY', 'Paraguay', 'Republic of Paraguay'), ('PS', 'PSE', 'Palestine, State of', 'the State of Palestine'), ('PF', 'PYF', 'French Polynesia'), ('QA', 'QAT', 'Qatar', 'State of Qatar'), ('RE', 'REU', 'Réunion'), ('RO', 'ROU', 'Romania'), ('RU', 'RUS', 'Russian Federation'), ('RW', 'RWA', 'Rwanda', 'Rwandese Republic'), ('SA', 'SAU', 'Saudi Arabia', 'Kingdom of Saudi Arabia'), ('SD', 'SDN', 'Sudan', 'Republic of the Sudan'), ('SN', 'SEN', 'Senegal', 'Republic of Senegal'), ('SG', 'SGP', 'Singapore', 'Republic of Singapore'), ('GS', 'SGS', 'South Georgia and the South Sandwich Islands'), ('SH', 'SHN', 'Saint Helena, Ascension and Tristan da Cunha'), ('SJ', 'SJM', 'Svalbard and Jan Mayen'), ('SB', 'SLB', 'Solomon Islands'), ('SL', 'SLE', 'Sierra Leone', 'Republic of Sierra Leone'), ('SV', 'SLV', 'El Salvador', 'Republic of El Salvador'), ('SM', 'SMR', 'San Marino', 'Republic of San Marino'), ('SO', 'SOM', 'Somalia', 'Federal Republic of Somalia'), ('PM', 'SPM', 'Saint Pierre and Miquelon'), ('RS', 'SRB', 'Serbia', 'Republic of Serbia'), ('SS', 'SSD', 'South Sudan', 'Republic of South Sudan'), ('ST', 'STP', 'Sao Tome and Principe', 'Democratic Republic of Sao Tome and Principe'), ('SR', 'SUR', 'Suriname', 'Republic of Suriname'), ('SK', 'SVK', 'Slovakia', 'Slovak Republic'), ('SI', 'SVN', 'Slovenia', 'Republic of Slovenia'), ('SE', 'SWE', 'Sweden', 'Kingdom of Sweden'), ('SZ', 'SWZ', 'Eswatini', 'Kingdom of Eswatini'), ('SX', 'SXM', 'Sint Maarten (Dutch part)'), ('SC', 'SYC', 'Seychelles', 'Republic of Seychelles'), ('SY', 'SYR', 'Syrian Arab Republic', 'Syria'), ('TC', 'TCA', 'Turks and Caicos Islands'), ('TD', 'TCD', 'Chad', 'Republic of Chad'), ('TG', 'TGO', 'Togo', 'Togolese Republic'), ('TH', 'THA', 'Thailand', 'Kingdom of Thailand'), ('TJ', 'TJK', 'Tajikistan', 'Republic of Tajikistan'), ('TK', 'TKL', 'Tokelau'), ('TM', 'TKM', 'Turkmenistan'), ('TL', 'TLS', 'Timor-Leste', 'Democratic Republic of Timor-Leste'), ('TO', 'TON', 'Tonga', 'Kingdom of Tonga'), ('TT', 'TTO', 'Trinidad and Tobago', 'Republic of Trinidad and Tobago'), ('TN', 'TUN', 'Tunisia', 'Republic of Tunisia'), ('TR', 'TUR', 'Türkiye', 'Republic of Türkiye'), ('TV', 'TUV', 'Tuvalu'), ('TW', 'TWN', 'Taiwan, Province of China', 'Taiwan'), ('TZ', 'TZA', 'Tanzania, United Republic of', 'Tanzania', 'United Republic of Tanzania'), ('UG', 'UGA', 'Uganda', 'Republic of Uganda'), ('UA', 'UKR', 'Ukraine'), ('UM', 'UMI', 'United States Minor Outlying Islands'), ('UY', 'URY', 'Uruguay', 'Eastern Republic of Uruguay'), ('US', 'USA', 'United States', 'United States of America'), ('UZ', 'UZB', 'Uzbekistan', 'Republic of Uzbekistan'), ('VA', 'VAT', 'Holy See (Vatican City State)'), ('VC', 'VCT', 'Saint Vincent and the Grenadines'), ('VE', 'VEN', 'Venezuela, Bolivarian Republic of', 'Venezuela', 'Bolivarian Republic of Venezuela'), ('VG', 'VGB', 'Virgin Islands, British', 'British Virgin Islands'), ('VI', 'VIR', 'Virgin Islands, U.S.', 'Virgin Islands of the United States'), ('VN', 'VNM', 'Viet Nam', 'Vietnam', 'Socialist Republic of Viet Nam'), ('VU', 'VUT', 'Vanuatu', 'Republic of Vanuatu'), ('WF', 'WLF', 'Wallis and Futuna'), ('WS', 'WSM', 'Samoa', 'Independent State of Samoa'), ('YE', 'YEM', 'Yemen', 'Republic of Yemen'), ('ZA', 'ZAF', 'South Africa', 'Republic of South Africa'), ('ZM', 'ZMB', 'Zambia', 'Republic of Zambia'), ('ZW', 'ZWE', 'Zimbabwe', 'Republic of Zimbabwe')]
COUNTRIES = {token.casefold(): row[0] for row in ISO_DATA for token in row}
COUNTRIES.update({
    'united states of america': 'US', 'usa': 'US', 'uk': 'GB', 'united kingdom': 'GB',
    'great britain': 'GB', 'russia': 'RU', 'south korea': 'KR', 'republic of korea': 'KR',
    'north korea': 'KP', 'vietnam': 'VN', 'taiwan': 'TW', 'iran': 'IR',
    'czech republic': 'CZ', 'turkey': 'TR', 'turkiye': 'TR', 'bolivia': 'BO',
    'macau': 'MO', 'hong kong sar': 'HK', 'uae': 'AE', 'ivory coast': 'CI',
    'democratic republic of the congo': 'CD', 'dr congo': 'CD', 'netherlands': 'NL',
})
COUNTRY_NAMES_EN = {row[0]: row[2] for row in ISO_DATA}
COUNTRY_NAMES_EN.update({'RU': 'Russia', 'KR': 'South Korea', 'TW': 'Taiwan', 'VN': 'Vietnam', 'TR': 'Turkey', 'MD': 'Moldova', 'CZ': 'Czechia'})
COUNTRY_NAMES_RU = {
    'DE': 'Германия', 'NL': 'Нидерланды', 'US': 'США', 'GB': 'Великобритания', 'FR': 'Франция',
    'RU': 'Россия', 'FI': 'Финляндия', 'SE': 'Швеция', 'NO': 'Норвегия', 'DK': 'Дания',
    'PL': 'Польша', 'CZ': 'Чехия', 'AT': 'Австрия', 'CH': 'Швейцария', 'IT': 'Италия',
    'ES': 'Испания', 'PT': 'Португалия', 'BE': 'Бельгия', 'IE': 'Ирландия', 'LU': 'Люксембург',
    'EE': 'Эстония', 'LV': 'Латвия', 'LT': 'Литва', 'RO': 'Румыния', 'BG': 'Болгария',
    'HU': 'Венгрия', 'GR': 'Греция', 'TR': 'Турция', 'UA': 'Украина', 'BY': 'Беларусь',
    'KZ': 'Казахстан', 'GE': 'Грузия', 'AM': 'Армения', 'AZ': 'Азербайджан', 'UZ': 'Узбекистан',
    'KG': 'Кыргызстан', 'MD': 'Молдова', 'RS': 'Сербия', 'HR': 'Хорватия', 'SI': 'Словения',
    'SK': 'Словакия', 'IS': 'Исландия', 'CY': 'Кипр', 'MT': 'Мальта', 'IL': 'Израиль',
    'AE': 'ОАЭ', 'SA': 'Саудовская Аравия', 'QA': 'Катар', 'IN': 'Индия', 'SG': 'Сингапур',
    'HK': 'Гонконг', 'TW': 'Тайвань', 'CN': 'Китай', 'JP': 'Япония', 'KR': 'Южная Корея',
    'VN': 'Вьетнам', 'TH': 'Таиланд', 'MY': 'Малайзия', 'ID': 'Индонезия', 'PH': 'Филиппины',
    'AU': 'Австралия', 'NZ': 'Новая Зеландия', 'CA': 'Канада', 'MX': 'Мексика', 'BR': 'Бразилия',
    'AR': 'Аргентина', 'CL': 'Чили', 'CO': 'Колумбия', 'PE': 'Перу', 'ZA': 'ЮАР', 'EG': 'Египет',
    'AL': 'Албания', 'BA': 'Босния и Герцеговина', 'ME': 'Черногория', 'MK': 'Северная Македония',
    'MO': 'Макао', 'MN': 'Монголия', 'PK': 'Пакистан', 'BD': 'Бангладеш', 'LK': 'Шри-Ланка',
}

BILIBILI_CN_MAP = {
    '中国': 'CN', '中国大陆': 'CN', '中国台湾': 'TW', '台湾': 'TW', '中国香港': 'HK', '香港': 'HK',
    '中国澳门': 'MO', '澳门': 'MO', '荷兰': 'NL', '德国': 'DE', '美国': 'US', '英国': 'GB',
    '法国': 'FR', '俄罗斯': 'RU', '日本': 'JP', '韩国': 'KR', '新加坡': 'SG', '加拿大': 'CA',
    '澳大利亚': 'AU', '新西兰': 'NZ', '印度': 'IN', '巴西': 'BR', '意大利': 'IT', '西班牙': 'ES',
    '葡萄牙': 'PT', '瑞士': 'CH', '瑞典': 'SE', '挪威': 'NO', '丹麦': 'DK', '芬兰': 'FI',
    '波兰': 'PL', '捷克': 'CZ', '奥地利': 'AT', '比利时': 'BE', '爱尔兰': 'IE', '罗马尼亚': 'RO',
    '保加利亚': 'BG', '匈牙利': 'HU', '希腊': 'GR', '乌克兰': 'UA', '白俄罗斯': 'BY', '哈萨克斯坦': 'KZ',
    '土耳其': 'TR', '以色列': 'IL', '阿联酋': 'AE', '阿拉伯联合酋长国': 'AE', '沙特阿拉伯': 'SA',
    '卡塔尔': 'QA', '南非': 'ZA', '埃及': 'EG', '越南': 'VN', '泰国': 'TH', '马来西亚': 'MY',
    '印度尼西亚': 'ID', '印尼': 'ID', '菲律宾': 'PH', '墨西哥': 'MX', '阿根廷': 'AR', '智利': 'CL',
    '哥伦比亚': 'CO', '秘鲁': 'PE', '卢森堡': 'LU', '冰岛': 'IS', '爱沙尼亚': 'EE', '拉脱维亚': 'LV',
    '立陶宛': 'LT', '斯洛伐克': 'SK', '斯洛文尼亚': 'SI', '克罗地亚': 'HR', '塞尔维亚': 'RS',
    '摩尔多瓦': 'MD', '格鲁吉亚': 'GE', '亚美尼亚': 'AM', '阿塞拜疆': 'AZ', '乌兹别克斯坦': 'UZ',
    '吉尔吉斯斯坦': 'KG', '塞浦路斯': 'CY', '马耳他': 'MT', '阿尔巴尼亚': 'AL', '黑山': 'ME',
    '北马其顿': 'MK', '波黑': 'BA', '巴基斯坦': 'PK', '孟加拉国': 'BD', '斯里兰卡': 'LK',
    '柬埔寨': 'KH', '老挝': 'LA', '缅甸': 'MM', '蒙古': 'MN', '摩洛哥': 'MA', '尼日利亚': 'NG',
    '肯尼亚': 'KE', '伊朗': 'IR', '伊拉克': 'IQ', '约旦': 'JO', '阿曼': 'OM', '科威特': 'KW',
    '巴林': 'BH', '黎巴嫩': 'LB', '委内瑞拉': 'VE', '厄瓜多尔': 'EC', '乌拉圭': 'UY', '巴拉圭': 'PY',
    '玻利维亚': 'BO', '巴拿马': 'PA', '哥斯达黎加': 'CR', '多米尼加': 'DO', '波多黎各': 'PR',
}
BILIBILI_CALLING_CODES = {
    86: 'CN', 886: 'TW', 852: 'HK', 853: 'MO', 31: 'NL', 49: 'DE', 33: 'FR', 44: 'GB',
    81: 'JP', 82: 'KR', 65: 'SG', 39: 'IT', 34: 'ES', 41: 'CH', 46: 'SE', 47: 'NO',
    45: 'DK', 358: 'FI', 48: 'PL', 43: 'AT', 32: 'BE', 353: 'IE', 351: 'PT', 420: 'CZ',
    40: 'RO', 36: 'HU', 30: 'GR', 380: 'UA', 375: 'BY', 90: 'TR', 972: 'IL', 971: 'AE',
    84: 'VN', 66: 'TH', 60: 'MY', 62: 'ID', 63: 'PH', 91: 'IN', 55: 'BR', 52: 'MX',
    54: 'AR', 56: 'CL', 27: 'ZA', 61: 'AU', 64: 'NZ', 352: 'LU', 354: 'IS', 372: 'EE',
    371: 'LV', 370: 'LT', 421: 'SK', 386: 'SI', 385: 'HR', 381: 'RS', 373: 'MD',
    995: 'GE', 374: 'AM', 994: 'AZ', 998: 'UZ', 357: 'CY', 356: 'MT', 359: 'BG',
}

# Major global airport / IXP IATA codes -> ISO 3166-1 alpha-2 for CDN edge PoP display.
IATA_COUNTRIES = {
    'AMS': 'NL', 'RTM': 'NL', 'GRQ': 'NL', 'FRA': 'DE', 'MUC': 'DE', 'BER': 'DE', 'TXL': 'DE',
    'DUS': 'DE', 'HAM': 'DE', 'STR': 'DE', 'CGN': 'DE', 'NUE': 'DE', 'LHR': 'GB', 'LGW': 'GB',
    'MAN': 'GB', 'EDI': 'GB', 'BHX': 'GB', 'CDG': 'FR', 'ORY': 'FR', 'MRS': 'FR', 'LYS': 'FR',
    'BOD': 'FR', 'MAD': 'ES', 'BCN': 'ES', 'LIS': 'PT', 'OPO': 'PT', 'MXP': 'IT', 'FCO': 'IT',
    'MIL': 'IT', 'PMO': 'IT', 'VCE': 'IT', 'ZRH': 'CH', 'GVA': 'CH', 'VIE': 'AT', 'BRU': 'BE',
    'LUX': 'LU', 'DUB': 'IE', 'ORK': 'IE', 'CPH': 'DK', 'ARN': 'SE', 'GOT': 'SE', 'OSL': 'NO',
    'HEL': 'FI', 'TLL': 'EE', 'RIX': 'LV', 'VNO': 'LT', 'WAW': 'PL', 'KRK': 'PL', 'GDN': 'PL',
    'PRG': 'CZ', 'BTS': 'SK', 'BUD': 'HU', 'OTP': 'RO', 'SOF': 'BG', 'ATH': 'GR', 'SKG': 'GR',
    'BEG': 'RS', 'ZAG': 'HR', 'LJU': 'SI', 'KIV': 'MD', 'KBP': 'UA', 'IEV': 'UA', 'MSQ': 'BY',
    'SVO': 'RU', 'DME': 'RU', 'VKO': 'RU', 'LED': 'RU', 'KZN': 'RU', 'SVX': 'RU', 'OVB': 'RU',
    'VVO': 'RU', 'KHV': 'RU', 'IST': 'TR', 'SAW': 'TR', 'ESB': 'TR', 'IZM': 'TR', 'TBS': 'GE',
    'EVN': 'AM', 'GYD': 'AZ', 'ALA': 'KZ', 'NQZ': 'KZ', 'TAS': 'UZ', 'FRU': 'KG', 'TLV': 'IL',
    'LCA': 'CY', 'MLA': 'MT', 'KEF': 'IS', 'DXB': 'AE', 'AUH': 'AE', 'DOH': 'QA', 'RUH': 'SA',
    'JED': 'SA', 'DMM': 'SA', 'MCT': 'OM', 'KWI': 'KW', 'BAH': 'BH', 'AMM': 'JO', 'CAI': 'EG',
    'JNB': 'ZA', 'CPT': 'ZA', 'DUR': 'ZA', 'LOS': 'NG', 'NBO': 'KE', 'CMN': 'MA',
    'SIN': 'SG', 'HKG': 'HK', 'TPE': 'TW', 'KHH': 'TW', 'MFM': 'MO', 'NRT': 'JP', 'HND': 'JP',
    'KIX': 'JP', 'FUK': 'JP', 'OKA': 'JP', 'ICN': 'KR', 'GMP': 'KR', 'PUS': 'KR', 'BOM': 'IN',
    'DEL': 'IN', 'BLR': 'IN', 'MAA': 'IN', 'HYD': 'IN', 'CCU': 'IN', 'PNQ': 'IN', 'BKK': 'TH',
    'DMK': 'TH', 'CNX': 'TH', 'KUL': 'MY', 'JHB': 'MY', 'PEN': 'MY', 'CGK': 'ID', 'SUB': 'ID',
    'DPS': 'ID', 'MNL': 'PH', 'CEB': 'PH', 'SGN': 'VN', 'HAN': 'VN', 'DAD': 'VN', 'PNH': 'KH',
    'VTE': 'LA', 'RGN': 'MM', 'CMB': 'LK', 'DAC': 'BD', 'KHI': 'PK', 'LHE': 'PK', 'ISB': 'PK',
    'PEK': 'CN', 'PVG': 'CN', 'SHA': 'CN', 'CAN': 'CN', 'SZX': 'CN', 'CTU': 'CN', 'SYD': 'AU',
    'MEL': 'AU', 'BNE': 'AU', 'PER': 'AU', 'ADL': 'AU', 'AKL': 'NZ', 'CHC': 'NZ', 'WLG': 'NZ',
    'IAD': 'US', 'EWR': 'US', 'JFK': 'US', 'LGA': 'US', 'BOS': 'US', 'PHL': 'US', 'ATL': 'US',
    'MIA': 'US', 'TPA': 'US', 'MCO': 'US', 'CLT': 'US', 'ORD': 'US', 'DTW': 'US', 'MSP': 'US',
    'DFW': 'US', 'IAH': 'US', 'AUS': 'US', 'DEN': 'US', 'SLC': 'US', 'PHX': 'US', 'LAS': 'US',
    'LAX': 'US', 'SAN': 'US', 'SJC': 'US', 'SFO': 'US', 'SMF': 'US', 'SEA': 'US', 'PDX': 'US',
    'HNL': 'US', 'ANC': 'US', 'YYZ': 'CA', 'YUL': 'CA', 'YVR': 'CA', 'YYC': 'CA', 'YOW': 'CA',
    'MEX': 'MX', 'GDL': 'MX', 'MTY': 'MX', 'QRO': 'MX', 'GRU': 'BR', 'GIG': 'BR', 'FOR': 'BR',
    'BSB': 'BR', 'POA': 'BR', 'CWB': 'BR', 'EZE': 'AR', 'SCL': 'CL', 'BOG': 'CO', 'MDE': 'CO',
    'LIM': 'PE', 'UIO': 'EC', 'PTY': 'PA', 'SJO': 'CR', 'MVD': 'UY', 'ASU': 'PY', 'CCS': 'VE',
}

DISNEY_PLUS_KEY = 'ZGlzbmV5JmFuZHJvaWQmMS4wLjA.bkeb0m230uUhv8qrAXuNu39tbE_mD5EEhM_NAcohjyA'
DISNEY_PLUS_QUERY = '{"query":"mutation registerDevice($registerDevice: RegisterDeviceInput!) { registerDevice(registerDevice: $registerDevice) { __typename } }","variables":{"registerDevice":{"applicationRuntime":"android","attributes":{"operatingSystem":"Android","operatingSystemVersion":"13"},"deviceFamily":"android","deviceLanguage":"en","deviceProfile":"phone","devicePlatformId":"android"}},"operationName":"registerDevice"}'
YOUTUBE_PREMIUM_QUERY = '{"context":{"client":{"clientName":"MWEB","clientVersion":"2.20261020.00.00","hl":"en","gl":"US"}},"browseId":"SPunlimited"}'

def country(value):
    if not isinstance(value, str):
        return None
    norm = value.strip().casefold()
    res = COUNTRIES.get(norm)
    if res:
        return res
    if norm.startswith('the '):
        return COUNTRIES.get(norm[4:])
    return None

def country_name(code, lang='ru'):
    if not code:
        return ''
    if lang == 'ru':
        return COUNTRY_NAMES_RU.get(code, COUNTRY_NAMES_EN.get(code, code))
    return COUNTRY_NAMES_EN.get(code, code)

def at(obj, path):
    try:
        for key in path.split('.'):
            obj = obj[int(key)] if isinstance(obj, list) else obj[key]
        return obj
    except (KeyError, IndexError, TypeError, ValueError):
        return None

def decode(body):
    try:
        return json.loads((body[4:] if body.startswith(")]}'") else body).strip())
    except (ValueError, TypeError):
        return None

def match(pattern, body):
    values = set(re.findall(pattern, body, re.I))
    return next(iter(values)) if len(values) == 1 else None

class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.regions = []
        self.footer = []
        self.footer_depth = 0
        self.text = []
    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == 'input' and attrs.get('name') == 'region':
            self.regions.append(attrs.get('value', ''))
        if self.footer_depth:
            if tag not in ('area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr'):
                self.footer_depth += 1
        elif 'uU7dJb' in attrs.get('class', '').split():
            self.footer_depth = 1
    def handle_endtag(self, tag):
        if self.footer_depth:
            self.footer_depth -= 1
    def handle_data(self, data):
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

def P(s, l, m, u, p='http', k='service_region', n=2, **kw):
    return Probe(s, l, m, u, p, k, n, **kw)

CATALOG = [
 P('ipify', 'ipify', 'observed_ip', 'https://api64.ipify.org?format=json', 'http', 'egress', 1),
 P('ifconfig', 'ifconfig.co', 'observed_ip', 'https://ifconfig.co/json', 'http', 'egress', 2),
 P('ipinfo_exit', 'IPinfo', 'observed_ip', 'https://ipinfo.io/json', 'http', 'egress', 2),
 P('cloudflare_exit', 'Cloudflare', 'observed_ip', 'https://www.cloudflare.com/cdn-cgi/trace', 'http', 'egress', 1),
 P('google', 'Google Accounts', 'accounts_region', 'https://accounts.google.com/v3/signin/identifier?flowName=GlifSetupAndroid', 'accounts', n=1, headers=('User-Agent: Mozilla/5.0',)),
 P('youtube', 'YouTube', 'sw_data', 'https://www.youtube.com/sw.js_data', 'json', n=1, path='0.2.0.0.1'),
 P('youtube', 'YouTube', 'html_region', 'https://www.youtube.com/', 'regex', n=1, path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"', headers=('User-Agent: Mozilla/5.0',)),
 P('gemini', 'Gemini', 'rpc_location', 'https://gemini.google.com/_/BardChatUi/data/batchexecute', 'rpc', n=1,
   data='f.req=' + json.dumps([[["K4WWud", json.dumps([[0], ["en-US"]], separators=(',', ':')), None, "generic"]]], separators=(',', ':')),
   headers=('Content-Type: application/x-www-form-urlencoded;charset=UTF-8', 'Accept-Language: en-US', 'User-Agent: Mozilla/5.0')),
 P('gemini', 'Gemini', 'html_alpha3', 'https://gemini.google.com/', 'regex', n=1, path=r',2,1,200,"([A-Z]{3})"', headers=('User-Agent: Mozilla/5.0',)),
 P('google_terms', 'Google Terms', 'country_version', 'https://policies.google.com/terms?hl=en', 'terms', 'service_region', 1),
 P('google_search', 'Google Search', 'homepage_footer', 'https://www.google.com/?hl=en', 'footer', n=2, headers=('User-Agent: Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36', 'Cookie: SOCS=CAI', 'Accept-Language: en-US')),
 P('google_search', 'Google Search', 'serp_ip_location', 'https://www.google.com/search?q=weather&hl=en&pws=0', 'serp', n=2, headers=('User-Agent: Mozilla/5.0', 'Accept-Language: en-US')),
 P('google_play', 'Google Play', 'footer', 'https://play.google.com/store?hl=en', 'play', n=2, headers=('Cookie: SOCS=CAI',)),
 P('chatgpt', 'ChatGPT', 'bootstrap_region', 'https://ab.chatgpt.com/v1/initialize', 'json', n=1, path='derived_fields.country', data='{}', headers=('Content-Type: application/json', 'Statsig-Api-Key: client-zUdXdSTygXJdzoE0sWTkP8GKTVsUMF2IRM7ShVO2JAG')),
 P('chatgpt', 'ChatGPT', 'html_ssr_country', 'https://chatgpt.com/', 'regex', n=1, path=r'"ip"\s*:\s*"[^"]+"\s*,\s*"country"\s*:\s*"([A-Z]{2})"'),
 P('chatgpt', 'ChatGPT', 'web', 'https://chatgpt.com/', 'http', 'availability', 1),
 P('claude', 'Claude', 'bootstrap', 'https://claude.ai/api/bootstrap', 'json', n=1, path='statsig.user.country', headers=('Anthropic-Client-Platform: android', 'User-Agent: Claude com.anthropic.claude/1.261023.20 (Android 30) Claude/1.261023.20')),
 P('claude', 'Claude', 'web', 'https://claude.ai/', 'http', 'availability', 1),
 P('netflix', 'Netflix', 'title_region', 'https://www.netflix.com/title/81280792', 'regex', path=r'"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Z]{2})"'),
 P('netflix', 'Netflix / Fast', 'client_location', 'https://api.fast.com/netflix/speedtest/v2?https=true&token=YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm&urlCount=1', 'json', path='client.location.country', n=1),
 P('spotify', 'Spotify', 'accounts_status', 'https://accounts.spotify.com/status', 'regex', path=r'"geoLocationCountryCode"\s*:\s*"([A-Z]{2})"', n=1),
 P('spotify', 'Spotify', 'signup_region', 'https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6', 'json', path='country', headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 # Public frontend application identifiers, not account/session credentials.
 P('twitch', 'Twitch', 'graphql_region', 'https://gql.twitch.tv/gql', 'json', path='0.data.requestInfo.countryCode', n=1,
   headers=('Content-Type: application/json', 'Client-Id: kimne78kx3ncx6brgo4mv6wki5h1ko'),
   data='[{"operationName":"VerifyEmail_CurrentUser","variables":{},"extensions":{"persistedQuery":{"version":1,"sha256Hash":"f9e7dcdf7e99c314c82d8f7f725fab5f99d1df3d7359b53c9ae122deec590198"}}}]'),
 P('reddit', 'Reddit', 'chat_widget', 'https://www.reddit.com/svc/shreddit/reddit-chat', 'regex', path=r'country="([A-Z]{2})"'),
 P('twitch', 'Twitch', 'page_region', 'https://www.twitch.tv/', 'regex', path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('reddit', 'Reddit', 'not_found_region', 'https://www.reddit.com/api/v1/not-found', 'regex', path=r'country code:\s*([A-Z]{2})'),
 P('tiktok', 'TikTok', 'privacy_region', 'https://www.tiktok.com/api/v1/web-cookie-privacy/config?appId=1988', 'json', path='body.appProps.region'),
 P('apple', 'Apple', 'gcc', 'https://gspe1-ssl.ls.apple.com/pep/gcc', 'plain'),
 P('steam', 'Steam', 'country_cookie', 'https://store.steampowered.com/', 'cookie', path=r'(?im)^set-cookie:\s*steamCountry=([A-Z]{2})(?:%|;|$)'),
 P('microsoft', 'Microsoft', 'login_country', 'https://login.live.com/', 'regex', path=r'"sRequestCountry"\s*:\s*"([A-Z]{2})"'),
 P('bing', 'Bing', 'page_region', 'https://www.bing.com/search?q=weather', 'regex', path=r'\bRegion\s*:\s*"([A-Z]{2})"'),
 P('jetbrains', 'JetBrains', 'geo', 'https://data.services.jetbrains.com/geo', 'json', path='code'),
 P('ookla', 'Ookla', 'sdk_location', 'https://www.speedtest.net/api/js/config-sdk', 'json', path='location.countryCode'),
 P('playstation', 'PlayStation', 'country_cookie', 'https://www.playstation.com/', 'cookie', path=r'(?im)^set-cookie:\s*country=([A-Z]{2})(?:;|$)'),
 P('primevideo', 'Prime Video', 'territory', 'https://www.primevideo.com/', 'regex', path=r'"currentTerritory"\s*:\s*"([A-Z]{2})"'),
 P('deezer', 'Deezer', 'offers_region', 'https://www.deezer.com/en/offers', 'regex', path=r"'country':\s*'([A-Z]{2})'"),
 P('paramount', 'Paramount+', 'redirect_territory', 'https://www.paramountplus.com/', 'redirect_country', n=3),
 P('disney', 'Disney+', 'physical_location_hdr', 'https://www.disneyplus.com/', 'header', n=2, path=r'(?im)^physical-location:\s*([A-Z]{2})\r?$'),
 P('disney', 'Disney+', 'bamgrid_region', 'https://disney.api.edge.bamgrid.com/graph/v1/device/graphql', 'json', n=2,
   path='extensions.sdk.session.location.countryCode', data=DISNEY_PLUS_QUERY,
   headers=('Content-Type: application/json', 'Authorization: Bearer ' + DISNEY_PLUS_KEY)),
 P('disney', 'Disney+', 'bamgrid_access', 'https://disney.api.edge.bamgrid.com/graph/v1/device/graphql', 'disney_access', 'availability', 2,
   data=DISNEY_PLUS_QUERY, headers=('Content-Type: application/json', 'Authorization: Bearer ' + DISNEY_PLUS_KEY)),
 P('disney', 'Disney+', 'page_country', 'https://www.disneyplus.com/', 'regex', path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('max', 'HBO Max', 'page_territory', 'https://www.max.com/', 'regex', n=3, path=r'"currentLocationTerritory"\s*:\s*"([A-Z]{2})"'),
 P('youtube_premium', 'YouTube Premium', 'innertube_browse', 'https://www.youtube.com/youtubei/v1/browse', 'yt_premium', 'availability', 1,
   data=YOUTUBE_PREMIUM_QUERY, headers=('Content-Type: application/json',)),
 P('youtube_premium', 'YouTube Premium', 'landing', 'https://www.youtube.com/premium', 'http', 'availability'),
 P('youtube_noads', 'YouTube No Ads', 'watch_ads', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ', 'yt_noads', 'availability', 2),
 P('youtube_music', 'YouTube Music', 'landing', 'https://music.youtube.com/', 'http', 'availability'),
 P('spotify_signup', 'Spotify Signup', 'signup_access', 'https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6', 'spotify_access', 'availability', 2,
   headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 P('google_search', 'Google Search', 'search_http', 'https://www.google.com/search?q=cats', 'google_search_access', 'availability', 2,
   headers=('Cookie: SOCS=CAI', 'Accept-Language: en-US,en;q=0.9')),
 P('gemini', 'Gemini', 'web', 'https://gemini.google.com/', 'http', 'availability', 1),
 P('aistudio', 'Google AI Studio', 'web', 'https://aistudio.google.com/', 'http', 'availability'),
 P('notebooklm', 'NotebookLM', 'web', 'https://notebooklm.google.com/', 'http', 'availability'),
 P('youtube_cdn', 'YouTube CDN', 'mapping', 'https://redirector.googlevideo.com/report_mapping?di=no', 'cdn_node', 'cdn', 2),
 P('netflix_cdn', 'Netflix CDN', 'fast_targets', 'https://api.fast.com/netflix/speedtest/v2?https=true&token=YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm&urlCount=1', 'netflix_cdn', 'cdn', 2),
 P('cloudflare_geo', 'Cloudflare GeoIP', 'trace_country', 'https://www.cloudflare.com/cdn-cgi/trace', 'regex', 'geoip', 2, path=r'(?m)^loc=([A-Z]{2})$'),
 P('cloudflare_cdn', 'Cloudflare CDN', 'speed_meta', 'https://speed.cloudflare.com/meta', 'cf_meta_cdn', 'cdn', 2, headers=('Referer: https://speed.cloudflare.com',)),
 P('cloudflare_cdn', 'Cloudflare CDN', 'trace', 'https://www.cloudflare.com/cdn-cgi/trace', 'trace_cdn', 'cdn', 2),
]

for s, l, u in [
 ('gemini_api', 'Gemini API', 'https://generativelanguage.googleapis.com/v1beta/models'),
 ('openai_api', 'OpenAI API', 'https://api.openai.com/v1/models'),
 ('anthropic_api', 'Anthropic API', 'https://api.anthropic.com/v1/models'),
 ('grok_api', 'Grok API', 'https://api.x.ai/v1/models'),
 ('openrouter_api', 'OpenRouter API', 'https://openrouter.ai/api/v1/auth/key'),
 ('groq_api', 'Groq API', 'https://api.groq.com/openai/v1/models'),
 ('together_api', 'Together API', 'https://api.together.xyz/v1/models'),
 ('fireworks_api', 'Fireworks API', 'https://api.fireworks.ai/inference/v1/models'),
 ('cohere_api', 'Cohere API', 'https://api.cohere.com/v1/models'),
 ('cerebras_api', 'Cerebras API', 'https://api.cerebras.ai/v1/models'),
 ('replicate_api', 'Replicate API', 'https://api.replicate.com/v1/models'),
 ('deepseek_api', 'DeepSeek API', 'https://api.deepseek.com/models'),
 ('mistral_api', 'Mistral API', 'https://api.mistral.ai/v1/models'),
 ('perplexity_api', 'Perplexity API', 'https://api.perplexity.ai/chat/completions'),
 ('hf_api', 'Hugging Face API', 'https://huggingface.co/api/whoami-v2'),
 ('elevenlabs_api', 'ElevenLabs API', 'https://api.elevenlabs.io/v1/user'),
 ('nvidia_api', 'NVIDIA NIM API', 'https://integrate.api.nvidia.com/v1/models'),
 ('sambanova_api', 'SambaNova API', 'https://api.sambanova.ai/v1/models'),
 ('github_copilot_api', 'GitHub Copilot API', 'https://api.githubcopilot.com/models'),
 ('cursor_api', 'Cursor API', 'https://api2.cursor.sh/'),
 ('qwen_api', 'Qwen API', 'https://dashscope-intl.aliyuncs.com/compatible-mode/v1/models'),
 ('qwen_cn', 'Qwen CN API', 'https://dashscope.aliyuncs.com/compatible-mode/v1/models'),
 ('kimi_api', 'Kimi API', 'https://api.moonshot.ai/v1/models'),
 ('kimi_cn', 'Kimi CN API', 'https://api.moonshot.cn/v1/models'),
 ('glm_api', 'GLM API', 'https://api.z.ai/api/paas/v4/models'),
 ('glm_cn', 'GLM CN API', 'https://open.bigmodel.cn/api/paas/v4/models'),
 ('minimax_api', 'MiniMax API', 'https://api.minimax.io/v1/models'),
 ('minimax_cn', 'MiniMax CN API', 'https://api.minimaxi.com/v1/models'),
 ('doubao_api', 'Doubao API', 'https://ark.cn-beijing.volces.com/api/v3/models'),
 ('siliconflow_api', 'SiliconFlow API', 'https://api.siliconflow.cn/v1/models'),
]:
    extra_hdrs = ('anthropic-version: 2023-06-01',) if s == 'anthropic_api' else (('Content-Type: application/json',) if s == 'perplexity_api' else ())
    extra_data = '{}' if s == 'perplexity_api' else ''
    CATALOG.append(P(s, l, 'api_http', u, 'http', 'availability', 2, headers=extra_hdrs, data=extra_data))

for s, l, u, n in [
 ('disney', 'Disney+', 'https://www.disneyplus.com/', 2), ('netflix', 'Netflix', 'https://www.netflix.com/', 2),
 ('spotify', 'Spotify', 'https://open.spotify.com/', 2), ('spotify_signup', 'Spotify Signup', 'https://www.spotify.com/signup', 2),
 ('reddit_guest', 'Reddit Guest', 'https://www.reddit.com/', 2), ('hulu', 'Hulu', 'https://www.hulu.com/', 3),
 ('max', 'HBO Max', 'https://www.max.com/', 3), ('amazon', 'Amazon', 'https://www.amazon.com/', 3),
 ('grok', 'Grok', 'https://grok.com/', 2), ('qwen', 'Qwen', 'https://chat.qwen.ai/', 2),
 ('perplexity', 'Perplexity', 'https://www.perplexity.ai/', 2), ('deepseek', 'DeepSeek', 'https://chat.deepseek.com/', 2),
 ('mistral', 'Le Chat', 'https://chat.mistral.ai/', 2), ('copilot', 'Copilot', 'https://copilot.microsoft.com/', 2),
 ('cursor', 'Cursor', 'https://cursor.com/', 2), ('windsurf', 'Windsurf', 'https://windsurf.com/', 2),
 ('midjourney', 'Midjourney', 'https://www.midjourney.com/', 2), ('elevenlabs', 'ElevenLabs', 'https://elevenlabs.io/', 2),
 ('suno', 'Suno', 'https://suno.com/', 2), ('runway', 'Runway', 'https://runwayml.com/', 2),
 ('manus', 'Manus', 'https://manus.im/', 2), ('v0', 'v0', 'https://v0.dev/', 2),
 ('lovable', 'Lovable', 'https://lovable.dev/', 2), ('character_ai', 'Character.AI', 'https://character.ai/', 2),
 ('dazn', 'DAZN', 'https://www.dazn.com/', 3), ('paramount', 'Paramount+', 'https://www.paramountplus.com/', 3),
 ('bbc', 'BBC iPlayer', 'https://www.bbc.co.uk/iplayer', 3), ('itvx', 'ITVX', 'https://www.itv.com/', 3),
 ('peacock', 'Peacock', 'https://www.peacocktv.com/', 3), ('crunchyroll', 'Crunchyroll', 'https://www.crunchyroll.com/', 3),
 ('apple_tv', 'Apple TV', 'https://tv.apple.com/', 2), ('discovery', 'Discovery+', 'https://www.discoveryplus.com/', 3),
 ('bilibili', 'Bilibili', 'https://www.bilibili.com/', 3), ('iqiyi', 'iQIYI', 'https://www.iq.com/', 3),
 ('abema', 'ABEMA', 'https://abema.tv/', 3), ('tver', 'TVer', 'https://tver.jp/', 3),
 ('niconico', 'Niconico', 'https://www.nicovideo.jp/', 3), ('viu', 'Viu', 'https://www.viu.com/', 3),
 ('hotstar', 'JioHotstar', 'https://www.hotstar.com/', 3), ('sonyliv', 'SonyLIV', 'https://www.sonyliv.com/', 3),
 ('ivi', 'Ivi', 'https://www.ivi.ru/', 3), ('kinopoisk', 'Kinopoisk', 'https://www.kinopoisk.ru/', 3),
 ('vk', 'VK', 'https://m.vk.com/', 3), ('rutube', 'Rutube', 'https://rutube.ru/', 3),
 ('pandora', 'Pandora', 'https://www.pandora.com/', 3), ('tidal', 'Tidal', 'https://tidal.com/', 3),
 ('soundcloud', 'SoundCloud', 'https://soundcloud.com/', 3), ('bandcamp', 'Bandcamp', 'https://bandcamp.com/', 3),
 ('espn', 'ESPN', 'https://www.espn.com/', 3), ('nba', 'NBA', 'https://www.nba.com/', 3),
 ('f1', 'F1 TV', 'https://f1tv.formula1.com/', 3), ('fubo', 'Fubo', 'https://www.fubo.tv/', 3),
 ('crave', 'Crave', 'https://www.crave.ca/', 3), ('stan', 'Stan', 'https://www.stan.com.au/', 3),
 ('tvnz', 'TVNZ', 'https://www.tvnz.co.nz/', 3),
 ('wavve', 'Wavve', 'https://www.wavve.com/', 3), ('tving', 'TVING', 'https://www.tving.com/', 3),
 ('coupang', 'Coupang Play', 'https://www.coupangplay.com/', 3), ('mytv', 'myTV SUPER', 'https://www.mytvsuper.com/', 3),
 ('now', 'NOW', 'https://www.nowtv.com/', 3), ('sky', 'Sky', 'https://www.sky.com/', 3),
 ('joyn', 'Joyn', 'https://www.joyn.de/', 3), ('rtl', 'RTL+', 'https://plus.rtl.de/', 3),
 ('arte', 'ARTE', 'https://www.arte.tv/', 3), ('canal', 'CANAL+', 'https://www.canalplus.com/', 3),
]:
    CATALOG.append(P(s, l, 'landing', u, 'http', 'availability', n))


# Only public, read-only provider metadata endpoints. Do not copy credential,
# playback token or login attempts from upstream scripts.
CATALOG += [
 P('abema', 'ABEMA', 'ip_check', 'https://api.abema.io/v1/ip/check?device=android', 'field', n=3, path='isoCountryCode'),
 P('dazn', 'DAZN', 'startup', 'https://startup.core.indazn.com/misl/v5/Startup', 'json', n=3, path='Region.GeolocatedCountry',
   data=json.dumps({'LandingPageKey': 'generic', 'Languages': 'en', 'Platform': 'web', 'PlatformAttributes': {}, 'Manufacturer': '', 'PromoCode': '', 'Version': '2'}),
   headers=('Content-Type: application/json',)),
 P('sling', 'Sling TV', 'geo', 'https://p-geo.movetv.com/geo', 'json', n=3, path='country'),
 P('iqiyi', 'iQIYI', 'client_header', 'https://www.iq.com/', 'header', n=3, path=r'(?im)^x-custom-client-ip:[^\r\n]*:([A-Z]{2})\s*$'),
 P('catchplay', 'Catchplay+', 'geo', 'https://sunapi.catchplay.com/geo', 'field', n=3, path='isoCode'),
 P('francetv', 'France TV', 'edge_geo', 'https://geo-info.ftven.fr/ws/edgescape.json', 'json', n=3, path='reponse.geo_info.country_code'),
 P('tvb', 'TVBAnywhere', 'geoip', 'https://uapisfm.tvbanywhere.com.sg/geoip/check/platform/android', 'json', n=3, path='country'),
 P('sbs', 'SBS on Demand', 'network', 'https://www.sbs.com.au/api/v3/network', 'field', n=3, path='country_code'),
 P('nhk', 'NHK+', 'geoip', 'https://location-plus.nhk.jp/geoip/area.json', 'field', n=3, path='country_code'),
 P('bilibili', 'Bilibili', 'zone', 'https://api.bilibili.com/x/web-interface/zone', 'bilibili', n=2),
 P('fubo', 'Fubo', 'location', 'https://api.fubo.tv/v3/location', 'field', n=3, path='country_code2', headers=('Origin: https://www.fubo.tv', 'Referer: https://www.fubo.tv/')),
 P('rakuten', 'Rakuten TV', 'market', 'https://gizmo.rakuten.tv/v3/me/start?classification_id=5&device_identifier=web&locale=en&market_code=uk', 'field', n=3, path='iso3166_code',
   data='{"device_metadata":{"brand":"web","model":"web","os":"linux","os_version":"1","serial_number":"1","uid":"1","app_version":"1","trusted_uid":false,"year":2025}}',
   headers=('Content-Type: application/json',)),
 P('mytv', 'myTV SUPER', 'session_region', 'https://www.mytvsuper.com/api/auth/getSession/self/', 'field', n=3, path='country_code'),
 P('hotstar', 'JioHotstar', 'geo_cookie', 'https://www.hotstar.com/', 'cookie', n=3, path=r'(?im)^set-cookie:[^\r\n]*?\bgeo=([A-Z]{2})(?:[,;\s]|$)'),
 P('zee5', 'ZEE5', 'country_cookie', 'https://www.zee5.com/', 'cookie', n=3, path=r'(?im)^set-cookie:[^\r\n]*?\bcountry=([A-Z]{2})(?:[;,\s]|$)'),
 P('eurosport', 'Eurosport', 'country_cookie', 'https://www.eurosport.com/', 'cookie', n=3, path=r'(?im)^set-cookie:[^\r\n]*?\beurosport_country_code=([A-Z]{2})(?:[;,\s]|$)'),
 P('skyshowtime', 'SkyShowtime', 'active_territory', 'https://www.skyshowtime.com/', 'cookie', n=3, path=r'(?im)^set-cookie:[^\r\n]*?\bactiveTerritory=([A-Z]{2})(?:[;,\s]|$)'),
 P('discovery', 'Discovery+', 'territory', 'https://global-prod.disco-api.com/bootstrapInfo', 'field', n=3, path='mainTerritoryCode',
   headers=('X-Disco-Client: WEB:UNKNOWN:dplus_us:25.2.0', 'X-Disco-Params: realm=go,bid=dplus,features=ar')),
 P('sonyliv', 'SonyLIV', 'user_location', 'https://apiv2.sonyliv.com/AGL/1.4/A/ENG/WEB/ALL/USER/ULD', 'field', n=3, path='country_code'),
 P('youtube_music', 'YouTube Music', 'page_region', 'https://music.youtube.com/', 'regex', path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('youtube_premium', 'YouTube Premium', 'page_region', 'https://www.youtube.com/premium', 'regex', path=r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'),
 P('sora', 'Sora', 'web', 'https://sora.chatgpt.com/', 'http', 'availability', 2),
 P('chatgpt', 'ChatGPT', 'edge_client_location', 'https://chatgpt.com/cdn-cgi/trace', 'regex', 'service_edge_geo', 1, path=r'(?m)^loc=([A-Z]{2})$'),
 P('claude', 'Claude', 'edge_client_location', 'https://claude.ai/cdn-cgi/trace', 'regex', 'service_edge_geo', 1, path=r'(?m)^loc=([A-Z]{2})$'),
 P('sora', 'Sora', 'edge_client_location', 'https://sora.chatgpt.com/cdn-cgi/trace', 'regex', 'service_edge_geo', 2, path=r'(?m)^loc=([A-Z]{2})$'),
 P('chatgpt', 'ChatGPT', 'compliance', 'https://api.openai.com/compliance/cookie_requirements', 'http', 'availability', 2),
 P('grok', 'Grok', 'web_region', 'https://grok.com/', 'response_region', n=2),
 P('claude', 'Claude', 'bootstrap_country', 'https://claude.ai/api/bootstrap', 'response_region', n=2, headers=('Anthropic-Client-Platform: android', 'User-Agent: Claude com.anthropic.claude/1.261023.20 (Android 30) Claude/1.261023.20')),
 P('copilot', 'Copilot', 'user_region', 'https://copilot.microsoft.com/c/api/user', 'json', 'service_region', 2, path='regionCode'),
 P('cursor', 'Cursor', 'country_cookie', 'https://cursor.com/', 'cookie', 'service_region', 2, path=r'(?im)^set-cookie:[^\r\n]*?\blogoCountry=([A-Z]{2})(?:[;,\s]|$)'),
 P('elevenlabs', 'ElevenLabs', 'country_cookie', 'https://elevenlabs.io/', 'cookie', 'service_region', 2, path=r'(?im)^set-cookie:[^\r\n]*?\bgeo_country=([A-Z]{2})(?:[;,\s]|$)'),
 P('midjourney', 'Midjourney', 'initial_geo', 'https://www.midjourney.com/', 'regex', 'service_region', 2, path=r'"initialGeo"\s*:\s*\{\s*"country"\s*:\s*"([A-Z]{2})"'),
]

# Geographic breadth from the regional references; country parsing is attempted
# for each actual service response, not inferred from its brand, domain or market.
for s, l, u in [
 ('britbox', 'BritBox', 'https://www.britbox.com/'), ('channel4', 'Channel 4', 'https://www.channel4.com/'),
 ('rai', 'RaiPlay', 'https://www.raiplay.it/'), ('skygo', 'Sky Go', 'https://www.sky.com/watch/sky-go'),
 ('dmm', 'DMM TV', 'https://tv.dmm.com/'), ('unext', 'U-NEXT', 'https://video.unext.jp/'),
 ('hulu_jp', 'Hulu Japan', 'https://www.hulu.jp/'), ('radiko', 'Radiko', 'https://radiko.jp/'),
 ('wowow', 'WOWOW', 'https://www.wowow.co.jp/'), ('fod', 'FOD', 'https://fod.fujitv.co.jp/'),
 ('lemino', 'Lemino', 'https://lemino.docomo.ne.jp/'), ('kktv', 'KKTV', 'https://www.kktv.me/'),
 ('litv', 'LiTV', 'https://www.litv.tv/'), ('hami', 'Hami Video', 'https://hamivideo.hinet.net/'),
 ('bahamut', 'Bahamut Anime', 'https://ani.gamer.com.tw/'), ('linetv', 'LINE TV', 'https://www.linetv.tw/'),
 ('viutv', 'ViuTV', 'https://viu.tv/'), ('nowe', 'Now E', 'https://www.nowe.com/'),
 ('naver', 'Naver TV', 'https://tv.naver.com/'), ('soop', 'SOOP / Afreeca', 'https://www.sooplive.co.kr/'),
 ('kocowa', 'KOCOWA', 'https://www.kocowa.com/'), ('watcha', 'Watcha', 'https://watcha.com/'),
 ('binge', 'Binge', 'https://binge.com.au/'), ('abciview', 'ABC iview', 'https://iview.abc.net.au/'),
 ('7plus', '7plus', 'https://7plus.com.au/'), ('neon', 'Neon', 'https://www.neontv.co.nz/'),
 ('skynz', 'Sky NZ', 'https://www.sky.co.nz/'), ('threenow', 'ThreeNow', 'https://www.threenow.co.nz/'),
 ('kayo', 'Kayo Sports', 'https://kayosports.com.au/'), ('directvgo', 'DGO', 'https://www.directvgo.com/'),
 ('mewatch', 'meWATCH', 'https://www.mewatch.sg/'), ('vidio', 'Vidio', 'https://www.vidio.com/'),
 ('trueid', 'TrueID', 'https://www.trueid.net/'), ('aisplay', 'AIS PLAY', 'https://aisplay.ais.co.th/'),
 ('tv360', 'TV360', 'https://tv360.vn/'), ('myvideo', 'MyVideo', 'https://www.myvideo.net.tw/'),
 ('viaplay', 'Viaplay', 'https://viaplay.com/'), ('molotov', 'Molotov', 'https://www.molotov.tv/'),
 ('zdf', 'ZDF', 'https://www.zdf.de/'), ('nlziet', 'NLZIET', 'https://www.nlziet.nl/'),
 ('videoland', 'Videoland', 'https://www.videoland.com/'), ('npo', 'NPO Start', 'https://npo.nl/start'),
 ('movistar', 'Movistar Plus+', 'https://www.movistarplus.es/'), ('tubi', 'Tubi', 'https://tubitv.com/'),
 ('pluto', 'Pluto TV', 'https://pluto.tv/'), ('philo', 'Philo', 'https://www.philo.com/'),
 ('starz', 'Starz', 'https://www.starz.com/'), ('shudder', 'Shudder', 'https://www.shudder.com/'),
 ('amcplus', 'AMC+', 'https://www.amcplus.com/'), ('fox', 'FOX', 'https://www.fox.com/'),
 ('cbcg', 'CBC Gem', 'https://gem.cbc.ca/'), ('acorn', 'Acorn TV', 'https://acorn.tv/'),
 ('dstv', 'DStv', 'https://www.dstv.com/'), ('bein', 'beIN Sports', 'https://www.beinsports.com/'),
 ('setanta', 'Setanta Sports', 'https://setantasports.com/'), ('nfl', 'NFL+', 'https://www.nfl.com/plus'),
 ('megogo', 'MEGOGO', 'https://megogo.net/'), ('amediateka', 'Amediateka', 'https://www.amediateka.ru/'),
 ('yandex_music', 'Yandex Music', 'https://music.yandex.ru/'), ('sound', 'Zvuk', 'https://zvuk.com/'),
 ('vk_music', 'VK Music', 'https://music.vk.com/'), ('telegram', 'Telegram Web', 'https://web.telegram.org/'),
 ('discord', 'Discord', 'https://discord.com/'), ('x', 'X', 'https://x.com/'),
 ('instagram', 'Instagram', 'https://www.instagram.com/'), ('facebook', 'Facebook', 'https://www.facebook.com/'),
 ('threads', 'Threads', 'https://www.threads.net/'), ('github', 'GitHub', 'https://github.com/'),
 ('google_drive', 'Google Drive', 'https://drive.google.com/'), ('google_maps', 'Google Maps', 'https://www.google.com/maps?hl=en'),
 ('gmail', 'Gmail', 'https://mail.google.com/'), ('google_news', 'Google News', 'https://news.google.com/'),
 ('google_shopping', 'Google Shopping', 'https://shopping.google.com/'), ('google_translate', 'Google Translate', 'https://translate.google.com/'),
 ('huggingface', 'Hugging Face', 'https://huggingface.co/'), ('poe', 'Poe', 'https://poe.com/'),
 ('meta_ai', 'Meta AI', 'https://www.meta.ai/'), ('kimi', 'Kimi', 'https://www.kimi.com/'),
 ('glm', 'GLM', 'https://chat.z.ai/'), ('minimax', 'MiniMax', 'https://www.minimax.io/'),
 ('doubao', 'Doubao', 'https://www.doubao.com/'),
]:
    lvl = 2 if s in ('instagram', 'google_maps', 'huggingface', 'poe', 'meta_ai', 'kimi', 'glm', 'minimax', 'doubao') else 3
    if s == 'facebook':
        hdrs = ('Sec-Fetch-Mode: navigate', 'Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8')
    elif s == 'google_maps':
        hdrs = ('Cookie: SOCS=CAI', 'Accept-Language: en-US')
    else:
        hdrs = ()
    CATALOG.append(P(s, l, 'landing', u, 'http', 'availability', lvl, headers=hdrs))

# Direct product metadata, not language selectors or third-party GeoIP.
CATALOG += [
 P('disney', 'Disney+', 'request_location', 'https://www.disneyplus.com/', 'response_region', n=2),
 P('disney', 'Disney+', 'market_redirect', 'https://www.disneyplus.com/', 'market_redirect', 'storefront_region', 2, path=r'^/([a-z]{2})-([a-z]{2})(?:/|$)'),
 P('max', 'HBO Max', 'country_cookie', 'https://www.max.com/', 'cookie', n=2, follow=False, path=r'(?im)^set-cookie:[^\r\n]*?\bcountryCode=([A-Z]{2})(?:[;,\s]|$)'),
 P('max', 'HBO Max', 'country_cookie_new', 'https://www.hbomax.com/', 'cookie', n=2, follow=False, path=r'(?im)^set-cookie:[^\r\n]*?\bcountryCode=([A-Z]{2})(?:[;,\s]|$)'),
 P('max', 'HBO Max', 'market_redirect', 'https://www.hbomax.com/', 'market_redirect', 'storefront_region', 2, path=r'^/([a-z]{2})/([a-z]{2})(?:/|$)'),
 P('paramount', 'Paramount+', 'market_redirect', 'https://www.paramountplus.com/', 'market_redirect', 'storefront_region', 2, path=r'^/([a-z]{2})(?:/|$)'),
 P('instagram', 'Instagram', 'polaris_country', 'https://www.instagram.com/', 'regex', n=2, path=r'"PolarisSiteData",\s*\[\],\s*\{\s*"country_code"\s*:\s*"([A-Z]{2})"'),
 P('apple_tv', 'Apple TV', 'geo_cookie', 'https://tv.apple.com/', 'cookie', n=2, path=r'(?im)^set-cookie:\s*geo=([A-Z]{2})(?:[;,\s]|$)'),
 P('google_news', 'Google News', 'redirect_gl', 'https://news.google.com/', 'news_redirect', 'storefront_region', 2),
 P('spotify_signup', 'Spotify Signup', 'signup_region', 'https://spclient.wg.spotify.com/signup/public/v1/account/?validate=1&key=142b583129b2df829de3656f9eb484e6', 'json', path='country', headers=('X-Client-Id: 9a8d2f0ce77a4e248bb71fefcb557637',)),
 P('reddit_guest', 'Reddit Guest', 'chat_widget', 'https://www.reddit.com/svc/shreddit/reddit-chat', 'regex', path=r'country="([A-Z]{2})"'),
 P('youtube_premium', 'YouTube Premium', 'purchase_country', 'https://www.youtube.com/premium', 'regex', path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('youtube_music', 'YouTube Music', 'settings_country', 'https://music.youtube.com/', 'regex', path=r'"countryCode"\s*:\s*"([A-Z]{2})"'),
 P('ookla', 'Ookla', 'client_config_xml', 'https://www.speedtest.net/speedtest-config.php', 'xml_client_country'),
 P('bing', 'Bing', 'redirect_market', 'https://www.bing.com/search?q=weather', 'bing_redirect'),
 P('playstation', 'PlayStation', 'store_country_cookie', 'https://store.playstation.com/', 'cookie', path=r'(?im)^set-cookie:[^\r\n]*?\bcountry=([A-Z]{2})(?:;|$)'),
 P('primevideo', 'Prime Video', 'current_country', 'https://www.primevideo.com/', 'field', path='currentCountryCode'),
 P('netflix', 'Netflix', 'request_country', 'https://www.netflix.com/', 'regex', path=r'"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Z]{2})"'),
 P('google_search', 'Google Search', 'search_context', 'https://www.google.com/search?q=weather&hl=en&pws=0', 'country_context', n=2, headers=('Cookie: SOCS=CAI',)),
 P('google_maps', 'Google Maps', 'app_options', 'https://www.google.com/maps?hl=en', 'maps_options', 'service_region', 2, headers=('Cookie: SOCS=CAI', 'Accept-Language: en-US')),
 P('aistudio', 'Google AI Studio', 'request_context', 'https://aistudio.google.com/', 'country_context', n=2),
 P('notebooklm', 'NotebookLM', 'request_context', 'https://notebooklm.google.com/', 'country_context', n=2),
 P('sbs', 'SBS on Demand', 'network_context', 'https://www.sbs.com.au/api/v3/network?context=odwebsite', 'field', n=3, path='country_code'),
]

# An edge observation is not the application's region. Only accept genuine
# trace replies from the service's own host, with an IP and valid PoP marker.
known_edge = {q.service for q in CATALOG if q.kind == 'service_edge_geo'}
for q in tuple(CATALOG):
    if q.kind not in ('availability', 'service_region', 'storefront_region') or q.service in known_edge:
        continue
    primary = next((x for x in CATALOG if x.service == q.service and x.kind == 'availability'), q)
    host = urlsplit(primary.url).hostname
    if not host or host.endswith(('.google.com', '.youtube.com', '.googleapis.com')):
        continue
    CATALOG.append(P(q.service, primary.label, 'host_edge_trace', 'https://' + host + '/cdn-cgi/trace',
                     'trace_country', 'service_edge_geo', primary.level))
    known_edge.add(q.service)

AI_EGRESS = {'chatgpt', 'claude', 'sora', 'openai_api', 'anthropic_api', 'grok', 'grok_api'}
CATALOG = [replace(q, parser='trace_country', method='edge_client_location' if q.service in AI_EGRESS else q.method)
           if q.kind == 'service_edge_geo' else q for q in CATALOG]

def reputation_probe(addr, label, provider):
    if provider == 'netcoffee':
        return P(provider, label, 'explicit_ip', 'https://ip.net.coffee/api/iprisk/' + str(addr), 'reputation', 'ip_reputation')
    if provider == 'ipnet':
        return P(provider, label, 'explicit_ip', 'https://ipnet.coffee/api/v1/ip/' + str(addr) + '?scenarios=claude,gpt,grok', 'reputation', 'ip_reputation')
    return P(provider, label, 'explicit_ip', 'https://api.ipquery.io/' + str(addr), 'reputation', 'ip_reputation')

REGION_JSON_PATHS = (
    'client.country', 'client.countryCode', 'client.country_code',
    'client.location.country', 'client.location.country_code', 'request.country', 'request.countryCode',
    'request.country_code', 'request.geolocation.country', 'geo.countryCode', 'geo.country_code',
    'geolocation.country', 'geolocation.countryCode', 'visitor.country', 'visitor.countryCode',
    'session.countryCode', 'session.location.countryCode', 'user.countryCode',
    'clientCountry', 'clientCountryCode', 'client_country', 'client_country_code', 'requestCountry',
    'requestCountryCode', 'request_country', 'request_country_code', 'currentRequestCountry', 'visitorCountry',
    'visitorCountryCode', 'visitor_country', 'userCountry', 'userCountryCode', 'ipCountry',
    'ipCountryCode', 'ip_country', 'ip_country_code', 'geoLocationCountryCode', 'geolocatedCountry',
    'GeolocatedCountry', 'currentLocationTerritory', 'extensions.sdk.session.location.countryCode',
    'data.attributes.currentLocationTerritory',
)
REGION_CONTEXT_FIELDS = (
    'clientCountry', 'clientCountryCode', 'client_country', 'client_country_code',
    'requestCountry', 'requestCountryCode', 'request_country', 'request_country_code',
    'visitorCountry', 'visitorCountryCode', 'visitor_country', 'ipCountry', 'ipCountryCode',
    'ip_country', 'ip_country_code', 'geoLocationCountryCode', 'geolocatedCountry',
    'GeolocatedCountry', 'currentLocationTerritory',
)
REGION_HEADERS = (
    'x-client-country', 'x-client-country-code', 'x-visitor-country',
    'x-visitor-country-code', 'x-request-country', 'x-request-country-code',
    'x-ip-country', 'x-ip-country-code', 'x-country-code', 'physical-location',
)

# Explicit-IP databases (never substitute for service country markers).
# Tuple: (service_id, label, url_template, path, parser, kind, headers, force_v4)
GEO = [
 ('country_is', 'country.is', 'https://api.country.is/{ip}', 'country', 'json', 'geoip', (), False),
 ('geojs', 'geojs.io', 'https://get.geojs.io/v1/ip/country.json?ip={ip}', '0.country', 'json', 'geoip', (), False),
 ('ipapi_co', 'ipapi.co', 'https://ipapi.co/{ip}/json/', 'country_code', 'json', 'geoip', ('Referer: https://ipapi.co/',), False),
 ('ipapi_is', 'ipapi.is', 'https://api.ipapi.is/?q={ip}', 'location.country_code', 'json', 'geoip', (), False),
 ('ipinfo', 'ipinfo.io', 'https://ipinfo.io/widget/demo/{ip}', 'data.country', 'json', 'geoip', (), False),
 ('ipquery', 'ipquery.io', 'https://api.ipquery.io/{ip}', 'location.country_code', 'json', 'geoip', (), False),
 ('ipwho', 'ipwho.is', 'https://ipwho.is/{ip}', 'country_code', 'json', 'geoip', (), False),
 ('ip2location', 'ip2location.io', 'https://api.ip2location.io/?ip={ip}', 'country_code', 'json', 'geoip', (), False),
 ('ipapi_demo', 'ip-api.com', 'https://demo.ip-api.com/json/{ip}?fields=status,countryCode,city', 'countryCode', 'json', 'geoip', ('Origin: https://ip-api.com',), True),
 ('ipregistry', 'ipregistry.co', 'https://api.ipregistry.co/{ip}?hostname=true&key=sb69ksjcajfs4c', 'location.country.code', 'json', 'geoip', ('Origin: https://ipregistry.co',), False),
 ('geoapify', 'geoapify.com', 'https://api.geoapify.com/v1/ipinfo?ip={ip}&apiKey=b8568cb9afc64fad861a69edbddb2658', 'country.iso_code', 'json', 'geoip', (), False),
 ('ifconfig_geo', 'ifconfig.co', 'https://ifconfig.co/country-iso?ip={ip}', '', 'plain', 'geoip', (), False),
 ('ipbase', 'ipbase.com', 'https://api.ipbase.com/v2/info?ip={ip}', 'data.location.country.alpha2', 'json', 'geoip', (), False),
 ('ripe', 'RIPE RIR', 'https://stat.ripe.net/data/rir-stats-country/data.json?resource={ip}', 'data.located_resources.0.location', 'json', 'registry', (), False),
 ('rdap', 'RDAP registry', 'https://rdap.org/ip/{ip}', 'country', 'json', 'registry', (), False),
]

def youtube_node_iata(node):
    if not node:
        return None
    for pat in (r'^([a-z]{3})[0-9]', r'^[a-z]+-([a-z]{3})[0-9]', r'^[a-z]{2}([a-z]{3})[a-z]-[a-z0-9]+$'):
        m = re.match(pat, node, re.I)
        if m:
            return m.group(1).upper()
    return None

def _maps_options_info(body):
    m = re.search(r'window\.APP_OPTIONS\s*=\s*(\[.+?\]);\s*window\.APP_INITIALIZATION_STATE\s*=', body, re.S)
    if m:
        arr = decode(m.group(1))
        if isinstance(arr, list) and len(arr) > 8 and isinstance(arr[8], list) and len(arr[8]) >= 2:
            code_raw = arr[8][1]
            name_raw = arr[8][2] if len(arr[8]) >= 3 else None
            if isinstance(code_raw, str) and country(code_raw):
                return country(code_raw), False
            if isinstance(name_raw, str) and country(name_raw):
                return country(name_raw), False
            if code_raw is None and isinstance(name_raw, str) and name_raw.strip().casefold() in ('global', 'weltweit', 'мир', 'world'):
                return None, True
    m2 = re.search(r'APP_OPTIONS\s*=\s*\[.{0,12000}?\["[a-zA-Z-]+",\s*(null|"[A-Za-z]{2}"),\s*"([^"]{2,60})"\]', body, re.S)
    if m2:
        code_tok, name_tok = m2.group(1), m2.group(2)
        if code_tok != 'null':
            cc = country(code_tok.strip('"'))
            if cc:
                return cc, False
        cc = country(name_tok)
        if cc:
            return cc, False
        if code_tok == 'null' and name_tok.strip().casefold() in ('global', 'weltweit', 'мир', 'world'):
            return None, True
    return None, False

def extract(p, body, headers, effective=None):
    val = city = node = iata = edge_country = None
    obj = decode(body)
    if p.parser == 'json':
        val = at(obj, p.path)
        if p.kind in ('geoip', 'registry') and isinstance(obj, dict) and (obj.get('success') is False or obj.get('error')):
            return None, None, None, None, None
        if p.service == 'ipapi_is':
            val = val or at(obj, 'location.country_code') or at(obj, 'country')
        if p.service == 'ipinfo':
            val = val or at(obj, 'country')
        if p.service == 'claude':
            val = val or at(obj, 'country') or at(obj, 'region.country')
        if p.service == 'rdap' and not val and isinstance(obj, dict):
            for ent in (obj.get('entities') or []):
                vc = ent.get('vcardArray') if isinstance(ent, dict) else None
                if isinstance(vc, list) and len(vc) > 1 and isinstance(vc[1], list):
                    for item in vc[1]:
                        if isinstance(item, list) and len(item) >= 4 and item[0] == 'adr':
                            lbl = item[1].get('label') if isinstance(item[1], dict) else None
                            if isinstance(lbl, str):
                                last_ln = lbl.strip().splitlines()[-1].strip()
                                if country(last_ln):
                                    val = last_ln
                                    break
                            if isinstance(item[3], list) and len(item[3]) >= 7 and country(item[3][6]):
                                val = item[3][6]
                                break
                if val:
                    break
        city = at(obj, 'city') or at(obj, 'location.city') or at(obj, 'data.city')
        if isinstance(city, dict):
            city = city.get('name') or at(city, 'names.en')
    elif p.parser == 'country_context':
        values = []
        for key in ('requestCountry', 'clientCountry', 'geoCountryCode', 'ipCountryCode', 'visitorCountry'):
            values += re.findall(r'"' + key + r'"\s*:\s*"([A-Z]{2,3})"', body)
        vals = {country(v) for v in values if country(v)}
        val = next(iter(vals)) if len(vals) == 1 else None
    elif p.parser == 'field':
        val = match(r'"' + re.escape(p.path) + r'"\s*:\s*"([^"]{1,80})"', body)
    elif p.parser == 'header':
        val = match(p.path, headers)
    elif p.parser == 'bilibili':
        cn_name = at(obj, 'data.country')
        if isinstance(cn_name, str):
            val = BILIBILI_CN_MAP.get(cn_name.strip()) or country(cn_name)
        if not val:
            cc = at(obj, 'data.country_code')
            if isinstance(cc, str) and cc.isdigit():
                cc = int(cc)
            val = BILIBILI_CALLING_CODES.get(cc)
    elif p.parser == 'response_region':
        values = []
        for path in REGION_JSON_PATHS:
            v = at(obj, path)
            if isinstance(v, dict):
                v = v.get('id') or v.get('code')
            values.append(v)
        for key in REGION_CONTEXT_FIELDS:
            values.extend(re.findall(r'"' + re.escape(key) + r'"\s*:\s*"([^"]{1,80})"', body))
        for key in REGION_HEADERS:
            values.extend(re.findall(r'(?im)^' + re.escape(key) + r':\s*([^\r\n]+)', headers))
        codes = {country(x) for x in values if country(x)}
        val = next(iter(codes)) if len(codes) == 1 else None
    elif p.parser == 'regex':
        val = match(p.path, body)
    elif p.parser == 'cookie':
        val = match(p.path, headers)
    elif p.parser == 'plain':
        val = body.strip()
    elif p.parser == 'maps_options':
        val, _ = _maps_options_info(body)
    elif p.parser == 'rpc':
        locations = set()
        for line in body.splitlines():
            if 'K4WWud' not in line:
                continue
            rows = decode(line)
            if not isinstance(rows, list):
                continue
            for row in rows:
                if isinstance(row, list) and len(row) > 2 and row[1] == 'K4WWud':
                    loc = at(decode(row[2]), '0.0')
                    if isinstance(loc, str):
                        bits = loc.rsplit(',', 1)
                        locations.add((country(bits[-1]), bits[0].strip() if len(bits) > 1 else None))
        locations = {x for x in locations if x[0]}
        if len(locations) == 1:
            val, city = next(iter(locations))
    elif p.parser in ('accounts', 'footer', 'terms', 'serp', 'play'):
        page = Page()
        page.feed(body)
        txt = ' '.join(' '.join(page.text).split())
        if p.parser == 'accounts':
            vals = {country(v) for v in page.regions if country(v)}
            val = next(iter(vals)) if len(vals) == 1 else None
        elif p.parser == 'footer':
            val = ' '.join(' '.join(page.footer).split())
            if not country(val):
                m_ci = re.search(
                    r'role=["\']contentinfo["\'][^>]*>(?:\s*<style\b[^>]*>.*?</style>)*\s*<div(?![^>]*\bjscontroller=)[^>]*>\s*([^<>]{2,80}?)\s*</div>',
                    body, re.I | re.S,
                )
                if m_ci and country(m_ci.group(1)):
                    val = m_ci.group(1)
            if not country(val):
                val = match(r'<(?:div|span)[^>]*class=["\'][^"\']*\b(?:O3yKUb|uU7dJb)\b[^"\']*["\'][^>]*>\s*([^<>]+)', body)
            if not country(val):
                utm_cc = match(r'utm_source=google-([A-Za-z]{2})\b', body)
                if utm_cc and utm_cc.upper() != 'ZZ':
                    val = utm_cc.upper()
        elif p.parser == 'terms':
            candidates = set()
            for near in re.split(r'Country version:\s*', txt, flags=re.I)[1:]:
                direct = country(near.strip())
                if direct:
                    candidates.add(direct)
                    continue
                names = [token for token in COUNTRIES if len(token) > 3 and
                         (near.casefold() == token or near.casefold().startswith(token + ' '))]
                if names:
                    candidates.add(COUNTRIES[max(names, key=len)])
                else:
                    first = near.split(' ', 1)[0].strip()
                    if country(first):
                        candidates.add(country(first))
            val = next(iter(candidates)) if len(candidates) == 1 else None
        elif p.parser == 'serp':
            loc = match(r'>([^<>]{2,100})</[^>]+>(?:\s*[-·•|]\s*|\s*<[^>]+>\s*){0,4}From your (?:internet|IP) address', body)
            if not loc:
                parts = [' '.join(x.split()) for x in page.text if x.strip()]
                for i, x in enumerate(parts):
                    if 'from your internet address' in x.casefold() or 'from your ip address' in x.casefold():
                        for back in range(1, min(4, i + 1)):
                            cand = parts[i - back].strip(' -·•|')
                            if not cand:
                                continue
                            if country(cand.rsplit(',', 1)[-1]):
                                loc = cand
                                break
                        if loc:
                            break
            if loc:
                bits = loc.rsplit(',', 1)
                val = bits[-1]
                city = bits[0].strip() if len(bits) > 1 else None
        elif p.parser == 'play':
            val = match(r'<div class="yVZQTb">([^<(]+)', body)
    elif p.parser == 'xml_client_country':
        import xml.etree.ElementTree as ET
        try:
            root = ET.fromstring(body)
            client = root.find('.//client')
            if client is not None:
                val = client.get('country')
        except ET.ParseError:
            pass
    elif p.parser == 'market_redirect':
        dest = urlsplit(effective or '')
        origin = urlsplit(p.url)
        if dest.hostname == origin.hostname and dest.path != origin.path:
            m = re.match(p.path, dest.path, re.I)
            if m:
                val = m.group(2) if p.service == 'disney' else m.group(1)
    elif p.parser == 'news_redirect':
        dest = urlsplit(effective or '')
        if dest.hostname == 'news.google.com':
            gls = parse_qs(dest.query).get('gl') or []
            if gls and len(gls[0]) == 2:
                val = gls[0]
    elif p.parser == 'bing_redirect':
        if urlsplit(effective or '').hostname == 'cn.bing.com':
            val = 'CN'
    elif p.parser == 'trace_country':
        if urlsplit(effective or p.url).hostname == urlsplit(p.url).hostname:
            ip = match(r'(?m)^ip=([^\r\n]+)\r?$', body)
            pop = match(r'(?m)^colo=([A-Z]{3})\r?$', body)
            try:
                ipaddress.ip_address(ip)
                if pop:
                    val = match(r'(?m)^loc=([A-Z]{2})\r?$', body)
            except (TypeError, ValueError):
                pass
    elif p.parser == 'redirect_country':
        dest = urlsplit(effective or '')
        if dest.hostname in ('www.paramountplus.com', 'paramountplus.com'):
            prefix = dest.path.strip('/').split('/')[0]
            val = prefix if len(prefix) == 2 else None
    elif p.parser == 'cdn_node':
        node = match(r'=>\s*([a-z0-9._-]+)', body)
        iata = youtube_node_iata(node)
        edge_country = IATA_COUNTRIES.get(iata) if iata else None
    elif p.parser == 'trace_cdn':
        node = match(r'(?m)^colo=([A-Z]{3})$', body)
        iata = node
        edge_country = IATA_COUNTRIES.get(iata) if iata else None
    elif p.parser == 'cf_meta_cdn':
        iata = at(obj, 'colo.iata')
        node = iata
        edge_country = country(at(obj, 'colo.cca2')) or (IATA_COUNTRIES.get(iata) if iata else None)
    elif p.parser == 'netflix_cdn':
        t_url = at(obj, 'targets.0.url') or ''
        m = re.match(r'^https://ipv[46]-([a-z0-9]+-([a-z]{3})[0-9]+[a-z0-9-]*)\.', t_url, re.I)
        if m:
            node = m.group(1)
            iata = m.group(2).upper()
        edge_country = country(at(obj, 'targets.0.location.country')) or (IATA_COUNTRIES.get(iata) if iata else None)
    resolved = country(val)
    return resolved, city if isinstance(city, str) and resolved else None, node, iata, edge_country

CHALLENGE = ('cf_chl_opt', 'cf-browser-verification', '<title>just a moment', 'unusual traffic from your computer network', 'id="captcha-form"', 'executechallenge()', '/__rd_verify_')
BLOCK = (
    'unsupported_country_region_territory', 'country, region, or territory not supported',
    'not available in your country', 'not available in your region', 'not offered in your country',
    'not available in your area', 'forbidden location', 'user location is not supported',
    'location is not supported', 'request not allowed',
)
AUTH_REQUIRED_403 = (
    'permission denied on the service', 'unregistered callers',
    'not authenticated', 'missing authentication', 'invalid api key',
)

def classify(p, family, code, body, headers, error=None, ms=None, effective=None, proxy=False, transport='native'):
    r = dict(
        service=p.service, label=p.label, method=p.method, kind=p.kind, source=p.url,
        http_method='POST' if p.data else 'GET', country=None, city=None, node=None, iata=None,
        edge_country=None, ip_version=family, family='IPv' + str(family), http_status=code,
        latency_ms=ms, status='unknown', error=error, parser_version='7', effective_url=effective,
        family_verified=not proxy, transport_family=family,
        signal_scope=(
            'service_edge_client_location' if p.kind == 'service_edge_geo'
            else 'storefront_redirect_market' if p.kind == 'storefront_region'
            else 'edge' if p.kind == 'cdn'
            else ('explicit_ip_database' if p.method == 'explicit_ip' else 'provider_observed_location') if p.kind == 'geoip'
            else 'registration' if p.kind == 'registry'
            else 'observed_exit' if p.kind == 'egress'
            else 'http_only' if p.kind == 'availability'
            else 'service_signaled_region'
        ),
        transport=transport, checked_at_utc=dt.datetime.now(dt.timezone.utc).isoformat(),
    )
    if effective:
        u = urlsplit(effective)
        r['effective_url'] = urlunsplit((u.scheme, u.netloc, u.path, '', ''))
    obj = decode(body)
    observed = at(obj, 'ip') or at(obj, 'query') or at(obj, 'client.ip') or at(obj, 'location.ip') or at(obj, 'data.ip')
    if p.service.startswith('cloudflare_') or p.kind == 'service_edge_geo':
        observed = match(r'(?m)^ip=([^\r\n]+)\r?$', body) or observed
    try:
        r['observed_ip'] = str(ipaddress.ip_address(observed))
    except (ValueError, TypeError):
        r['observed_ip'] = None
    if p.method == 'explicit_ip':
        r['queried_ip'] = None
        for part in re.split(r'[/=?&]', p.url):
            try:
                r['queried_ip'] = str(ipaddress.ip_address(part))
                break
            except ValueError:
                pass
        if r['observed_ip'] and r['queried_ip'] and r['observed_ip'] != r['queried_ip']:
            r['error'] = 'provider_ip_mismatch'
            return r
    lower = body.lower()
    lower_hdrs = (headers or '').lower()
    if error:
        return r
    if (
        any(x in lower for x in CHALLENGE)
        or (effective and urlsplit(effective).path.startswith('/sorry/'))
        or ('x-amzn-waf-action:' in lower_hdrs and ('challenge' in lower_hdrs or 'captcha' in lower_hdrs))
    ):
        if p.parser == 'google_search_access':
            r.update(status='ip_blocked', error='challenge')
        else:
            r['error'] = 'challenge'
        return r
    if effective and urlsplit(effective).hostname in ('consent.google.com', 'consent.youtube.com'):
        r['error'] = 'consent_required'
        return r
    if p.kind == 'egress':
        if code == 200 and r['observed_ip']:
            observed_family = ipaddress.ip_address(r['observed_ip']).version
            r.update(status='ip_observed', error=None, family_verified=observed_family == family)
        else:
            r['error'] = 'observed_ip_unavailable'
        return r
    if code == 200 and isinstance(obj, dict) and obj.get('success') is not False and not obj.get('error'):
        traits = {}
        if p.service == 'ipapi_is':
            traits = {name: obj[key] for name, key in (
                ('hosting', 'is_datacenter'), ('vpn', 'is_vpn'), ('proxy', 'is_proxy'),
                ('tor', 'is_tor'), ('abuser', 'is_abuser'), ('mobile', 'is_mobile'))
                if type(obj.get(key)) is bool}
        elif p.service == 'ipquery':
            traits = {name: at(obj, 'risk.' + key) for name, key in (
                ('hosting', 'is_datacenter'), ('vpn', 'is_vpn'), ('proxy', 'is_proxy'),
                ('tor', 'is_tor'), ('abuser', 'is_abuser'))
                if type(at(obj, 'risk.' + key)) is bool}
        if traits:
            r['ip_traits'] = traits
    if p.kind == 'ip_reputation':
        if code != 200 or not isinstance(obj, dict) or obj.get('success') is False or obj.get('error'):
            r['error'] = 'http_' + str(code) if code != 200 else 'reputation_unavailable'
            return r
        if p.service == 'netcoffee':
            score = at(obj, 'trust_score')
            if score is None:
                score = at(obj, 'trustScore')
        elif p.service == 'ipnet':
            score = at(obj, 'score')
        else:
            score = at(obj, 'risk.risk_score')
        if type(score) not in (int, float) or not 0 <= score <= 100:
            r['error'] = 'reputation_score_unavailable'
            return r
        flags_src = at(obj, 'risk' if p.service == 'ipquery' else 'flags')
        flags = {k: v for k, v in flags_src.items() if type(v) is bool} if isinstance(flags_src, dict) else {}
        if p.service == 'netcoffee' and not flags:
            flags = {k: obj[k] for k in ('is_datacenter', 'is_vpn', 'is_proxy', 'is_tor', 'is_abuser') if type(obj.get(k)) is bool}
        rep_type = at(obj, 'type') or at(obj, 'company_type') or at(obj, 'asn_kind')
        r.update(
            status='reputation_observed', error=None, reputation_score=score,
            score_direction='higher_risk' if p.service == 'ipquery' else 'higher_trust',
            trust_score=100 - score if p.service == 'ipquery' else score,
            reputation_complete=at(obj, 'data_complete') if p.service == 'ipnet' else None,
            reputation_flags=flags,
            reputation_scenarios={k: v.get('verdict') for k, v in (at(obj, 'scenarios') or {}).items() if isinstance(v, dict) and isinstance(v.get('verdict'), str)} if isinstance(at(obj, 'scenarios'), dict) else {},
            reputation_type=rep_type if isinstance(rep_type, str) else None,
            signal_scope='third_party_ip_reputation', country=None,
        )
        return r
    if p.kind == 'availability':
        dest = urlsplit(effective or '')
        path = dest.path.casefold()
        if p.parser == 'yt_premium':
            if code == 200:
                if 'premiumPurchaseButtonRenderer' in body:
                    r.update(status='http_reachable', feature_verified=True, error=None)
                else:
                    r.update(status='region_rejected', error='explicit_region_message')
            else:
                r['error'] = 'http_' + str(code)
            return r
        if p.parser == 'yt_noads':
            if code == 200 and 'ytInitialPlayerResponse' in body:
                if 'SLOT_TYPE_PLAYER_BYTES' in body:
                    r.update(status='region_rejected', error='video_ads')
                else:
                    r.update(status='http_reachable', feature_verified=True, error=None)
            else:
                r['error'] = 'http_' + str(code) if code != 200 else 'unexpected_response'
            return r
        if p.parser == 'spotify_access':
            st = at(obj, 'status')
            launched = at(obj, 'is_country_launched')
            if st in (120, 320, '120', '320') or launched is False:
                r.update(status='region_rejected', error='explicit_region_message')
            elif launched is True:
                r.update(status='http_reachable', feature_verified=True, error=None)
            else:
                r['error'] = 'http_' + str(code) if code != 200 else 'unexpected_response'
            return r
        if p.parser == 'disney_access':
            supported = at(obj, 'extensions.sdk.session.inSupportedLocation')
            err_msg = str(at(obj, 'errors.0.message') or '').lower()
            if supported is True:
                r.update(status='http_reachable', feature_verified=True, error=None)
            elif supported is False or 'forbidden location' in err_msg:
                r.update(status='region_rejected', error='explicit_region_message')
            else:
                r['error'] = 'http_' + str(code) if code != 200 else 'unexpected_response'
            return r
        if p.parser == 'google_search_access':
            if code == 429 or '/sorry/' in path:
                r.update(status='ip_blocked', error='challenge')
            elif code == 200 and 'enablejs' in lower:
                r.update(status='http_reachable', feature_verified=True, error=None)
            elif code and 200 <= code < 300:
                r.update(status='http_reachable', error='account_or_playback_not_verified')
            else:
                r['error'] = 'http_' + str(code)
            return r
        if p.service == 'notebooklm' and 'unsupported' in parse_qs(dest.query).get('location', []):
            r.update(status='region_rejected', error='restriction_redirect')
            return r
        if p.service in ('notebooklm', 'aistudio') and dest.hostname == 'accounts.google.com':
            r.update(status='auth_required', error='sign_in_required')
            return r
        if any(x in path for x in ('/servicerestricted', '/unavailable', '/geo-blocked', '/region-restricted', '/unsupported-country', '/unsupported_country')):
            r.update(status='region_rejected', error='restriction_redirect')
            return r
        if any(x in lower for x in BLOCK):
            r.update(status='region_rejected', error='explicit_region_message')
        elif code == 401 or (code in (400, 403) and p.service.endswith(('_api', '_cn')) and any(x in lower for x in AUTH_REQUIRED_403 + ('missing required authorization header', 'missing authorization'))):
            r.update(status='auth_required', error='credentials_not_supplied')
        elif code == 403 and (p.service == 'reddit_guest' or p.service.endswith(('_api', '_cn'))):
            r.update(status='ip_blocked', error='http_403_ip_blocked')
        elif code and 200 <= code < 300:
            r.update(status='http_reachable', error='account_or_playback_not_verified')
        else:
            r['error'] = 'http_' + str(code)
        return r
    if code == 402 and p.service == 'maxmind':
        r['error'] = 'daily_limit'
        return r
    if code == 400 and p.service == 'catchplay':
        cp_cc = country(match(r'The location ([A-Z]{2}) is not allowed', body))
        if cp_cc:
            r.update(country=cp_cc, status='marker_observed', error='region_rejected_location')
            return r
    if code == 403 and (
        p.service == 'reddit'
        or (p.service == 'abema' and 'anonymous_ip' in lower)
        or (p.service == 'sonyliv' and 'epdblocked' in lower)
        or (p.service == 'rakuten' and 'forbidden_vpn' in lower)
    ):
        r['error'] = 'ip_blocked'
        return r
    if code in (401, 403, 429) or not code or not (200 <= code < 300 or (p.service == 'reddit' and code == 404) or (not p.follow and p.parser == 'cookie' and 300 <= code < 400)):
        r['error'] = 'http_' + str(code)
        return r
    if p.parser in ('response_region', 'country_context') and effective:
        original = urlsplit(p.url).hostname or ''
        final = urlsplit(effective).hostname or ''
        if re.sub(r'^www\.', '', original) != re.sub(r'^www\.', '', final):
            r['error'] = 'cross_origin_redirect'
            return r
    try:
        c, city, node, iata, edge_country = extract(p, body, headers, effective)
    except (ValueError, TypeError, AttributeError, IndexError):
        c = city = node = iata = edge_country = None
    if p.kind == 'service_edge_geo' and r['observed_ip']:
        r['family_verified'] = ipaddress.ip_address(r['observed_ip']).version == family
        if not proxy and not r['family_verified']:
            r['error'] = 'observed_family_mismatch'
            return r
    if c or node or edge_country:
        r.update(
            country=None if p.kind == 'cdn' else c,
            city=city, node=node, iata=iata, edge_country=edge_country,
            status='marker_observed', error=None,
        )
        if p.service == 'gemini' and p.method == 'html_alpha3':
            raw_m = match(p.path, body)
            if raw_m:
                r['raw_marker'] = raw_m.upper()
    else:
        if p.service.startswith('google') and (
            'value="ZZ"' in body or "value='ZZ'" in body
            or 'Unknown Region' in body
            or (p.parser == 'footer' and bool(re.search(r'utm_source=google-ZZ\b', body, re.I)))
            or (p.parser == 'maps_options' and _maps_options_info(body)[1])
        ):
            r['unrecognized_region'] = 'ZZ'
            r['error'] = 'google_unknown_region_zz'
        elif p.service == 'gemini' and p.method == 'rpc_location' and 'K4WWud' in body and '"[[]]"' in body:
            r['error'] = 'google_empty_location'
        elif p.service == 'google_search' and p.method == 'serp_ip_location' and ('enablejs' in lower or 'sg_trbl' in lower):
            r['error'] = 'js_required'
        else:
            r['error'] = 'marker_unavailable'
    return r

class NativeHTTP:
    """libcurl easy API. Each request starts with a fresh handle, no cookie jar."""
    def __init__(self, ca_file=None):
        self.ca_file = ca_file
        lib = ctypes.util.find_library('curl')
        if not lib:
            raise RuntimeError('libcurl unavailable')
        self.lib = C.CDLL(lib)
        self.lib.curl_global_init.argtypes = [C.c_long]
        if self.lib.curl_global_init(3):
            raise RuntimeError('libcurl initialization failed')
        self.lib.curl_easy_init.restype = C.c_void_p
        self.lib.curl_easy_setopt.argtypes = [C.c_void_p, C.c_int]
        self.lib.curl_easy_getinfo.argtypes = [C.c_void_p, C.c_int]
        self.lib.curl_easy_perform.argtypes = [C.c_void_p]
        self.lib.curl_easy_cleanup.argtypes = [C.c_void_p]
        self.lib.curl_slist_append.argtypes = [C.c_void_p, C.c_char_p]
        self.lib.curl_slist_append.restype = C.c_void_p
        self.lib.curl_slist_free_all.argtypes = [C.c_void_p]
        self.lib.curl_easy_strerror.argtypes = [C.c_int]
        self.lib.curl_easy_strerror.restype = C.c_char_p

    def request(self, p, family, bind, proxy, timeout):
        start = time.monotonic()
        lib = self.lib
        handle = lib.curl_easy_init()
        if not handle:
            return None, '', '', 'init_failed', 0, None
        body = bytearray()
        headers = bytearray()
        slist = None
        keepalive = []
        CALLBACK = C.CFUNCTYPE(C.c_size_t, C.c_void_p, C.c_size_t, C.c_size_t, C.c_void_p)
        @CALLBACK
        def on_body(ptr, size, n, _):
            count = size * n
            if len(body) + count > 12_000_000:
                return 0
            body.extend(C.string_at(ptr, count))
            return count
        @CALLBACK
        def on_header(ptr, size, n, _):
            count = size * n
            data = C.string_at(ptr, count)
            if data.startswith(b'HTTP/'):
                headers.clear()
                body.clear()
            if len(headers) + count > 100_000:
                return 0
            headers.extend(data)
            return count
        def opt(key, value):
            if isinstance(value, str):
                value = C.c_char_p(value.encode())
                keepalive.append(value)
            if isinstance(value, int):
                value = C.c_long(value)
            if lib.curl_easy_setopt(handle, key, value):
                raise RuntimeError('libcurl_setopt_' + str(key))
        try:
            for k, v in [
                (10002, p.url), (10004, proxy or ''), (10177, ''), (113, 1 if family == 4 else 2),
                (99, 1), (155, timeout * 1000), (156, min(7, timeout) * 1000), (52, int(p.follow)), (68, 8),
                (181, 2), (182, 2), (10018, 'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0'),
                (10102, ''), (20011, on_body), (20079, on_header),
            ]:
                opt(k, v)
            if self.ca_file:
                opt(10065, self.ca_file)
            if bind:
                opt(10062, bind)
            has_lang = any(h.lower().startswith('accept-language:') for h in p.headers)
            hdrs = p.headers if has_lang else ('Accept-Language: en-US', *p.headers)
            for h in hdrs:
                new = lib.curl_slist_append(slist, h.encode())
                if not new:
                    raise RuntimeError('header_allocation_failed')
                slist = new
            opt(10023, C.c_void_p(slist))
            if p.data:
                opt(10015, p.data)
                opt(60, len(p.data.encode()))
            rc = lib.curl_easy_perform(handle)
            code = C.c_long()
            url = C.c_char_p()
            lib.curl_easy_getinfo(handle, 0x200002, C.byref(code))
            lib.curl_easy_getinfo(handle, 0x100001, C.byref(url))
            error = lib.curl_easy_strerror(rc).decode(errors='replace') if rc else None
            return code.value or None, body.decode(errors='replace'), headers.decode(errors='replace'), error, round((time.monotonic() - start) * 1000), url.value.decode(errors='replace') if url.value else None
        except RuntimeError as e:
            return None, '', '', str(e), round((time.monotonic() - start) * 1000), None
        finally:
            lib.curl_easy_cleanup(handle)
            if slist:
                lib.curl_slist_free_all(slist)

def _extract_cookies(headers):
    pairs = {}
    for m in re.finditer(r'(?im)^set-cookie:\s*([^=;\r\n]+)=([^;\r\n]*)', headers):
        pairs[m.group(1).strip()] = m.group(2).strip()
    return pairs

def _yt_noads_request(p, family, http, bind, proxy, timeout, yt_lang):
    base_cookies = {'SOCS': 'CAI', 'PREF': 'hl=' + yt_lang}
    hdrs = ('Accept-Language: ' + yt_lang, 'Cookie: ' + '; '.join(f'{k}={v}' for k, v in base_cookies.items()))
    args = http.request(replace(p, headers=hdrs), family, bind, proxy, timeout)
    if args[3] or args[0] != 200:
        return args
    jar = dict(base_cookies)
    jar.update(_extract_cookies(args[2]))
    for _ in range(2):
        hdrs = ('Accept-Language: ' + yt_lang, 'Cookie: ' + '; '.join(f'{k}={v}' for k, v in jar.items()))
        args = http.request(replace(p, headers=hdrs), family, bind, proxy, timeout)
        if args[3] or args[0] != 200:
            return args
        jar.update(_extract_cookies(args[2]))
        if 'ytInitialPlayerResponse' in args[1] and 'SLOT_TYPE_PLAYER_BYTES' in args[1]:
            return args
    return args

def execute(p, family, http, bind='', proxy='', timeout=8, fixture=None, allow_db_v4=False, force_v4=False, cache=None, cache_lock=None, yt_lang='ru'):
    transport_family = family
    if fixture is not None:
        data = fixture.get(p.service + '/' + p.method + '/' + str(family), fixture.get(p.service + '/' + p.method, {}))
        args = (data.get('code'), data.get('body', ''), data.get('headers', ''), data.get('error', 'fixture_missing' if not data else None), 0, data.get('effective_url', p.url))
    elif http is None:
        args = (None, '', '', 'libcurl_unavailable', None, None)
    elif p.parser == 'yt_noads':
        args = _yt_noads_request(p, family, http, bind, proxy, timeout, yt_lang)
    else:
        req_family = 4 if (force_v4 and family == 6 and not proxy and (not bind or allow_db_v4)) else family
        req_bind = '' if req_family != family else bind
        key = (req_family, req_bind, proxy, p.url, p.data, p.headers, p.follow)
        cached = None
        if cache is not None and cache_lock is not None:
            with cache_lock:
                cached = cache.get(key)
        if cached is not None:
            args = cached
            transport_family = req_family
        else:
            args = http.request(p, req_family, req_bind, proxy, timeout)
            transport_family = req_family
            if p.method == 'explicit_ip' and req_family == 6 and (not bind or allow_db_v4) and not proxy and args[3]:
                args = http.request(p, 4, '', '', timeout)
                transport_family = 4
            if cache is not None and cache_lock is not None:
                with cache_lock:
                    cache[key] = args
    opts = dict(proxy=bool(proxy), transport='fixture' if fixture is not None else 'native')
    primary = classify(p, family, *args, **opts)
    primary['transport_family'] = transport_family
    if transport_family != family:
        primary['family_verified'] = False
    if p.kind == 'availability':
        regional = replace(p, kind='service_region', method=p.method + '_region', parser='response_region')
        return [primary, classify(regional, family, *args, **opts)]
    return [primary]

_WORD_STOP = {'the', 'of', 'and', 'republic', 'island', 'islands', 'saint', 'st'}

def _region_words(name):
    return frozenset(w for w in re.findall(r'[a-z]+', name.casefold()) if w and w not in _WORD_STOP)

def _country_word_sets(code):
    sets = []
    for row in ISO_DATA:
        if row[0] == code:
            for item in row[2:]:
                w = _region_words(item)
                if w:
                    sets.append(w)
    extra = {'CD': ['Democratic Republic of the Congo'], 'MO': ['Macau'], 'US': ['United States'], 'GB': ['United Kingdom'], 'KR': ['South Korea'], 'VN': ['Vietnam'], 'TR': ['Turkey'], 'CZ': ['Czechia', 'Czech Republic'], 'TW': ['Taiwan']}.get(code, [])
    for item in extra:
        sets.append(_region_words(item))
    return sets

def _check_gemini_official_lists(http, family, bind, proxy, timeout, country_code):
    out = []
    if not country_code or http is None:
        return out
    target_sets = _country_word_sets(country_code)
    for svc, label, url, is_md in (
        ('gemini_web_support', 'Gemini Web', 'https://support.google.com/gemini/answer/13575153?hl=en', False),
        ('gemini_api_support', 'Gemini API', 'https://aistudio.google.com/docs/available-regions.md', True),
    ):
        probe = P(svc, label, 'official_regions', url, 'http', 'availability', 1)
        code, body, _, err, ms, eff = http.request(probe, family, bind, proxy, timeout)
        r = classify(probe, family, code, '', '', error=err, ms=ms, effective=eff, proxy=bool(proxy), transport='native')
        if not err and code == 200:
            if is_md:
                names = [ln[2:].strip() for ln in body.splitlines() if ln.startswith('* ')]
            else:
                part = body.split('Supported countries', 1)[1] if 'Supported countries' in body else ''
                names = [re.sub(r'&[a-z]+;', ' ', x).strip() for x in re.findall(r'<li>([^<]+)</li>', part)]
            if names:
                listed = {_region_words(n) for n in names if n}
                if any(ts in listed for ts in target_sets):
                    r.update(status='http_reachable', feature_verified=True, error=None)
                else:
                    r.update(status='region_rejected', error='not_in_official_regions')
            else:
                r['error'] = 'region_list_unavailable'
        r['source_bind'] = bind or None
        out.append(r)
    return out

def _fetch_maxmind_token(http, family, bind, proxy, timeout):
    if http is None:
        return None, 'libcurl_unavailable'
    p1 = P('maxmind', 'MaxMind', 'demo_page', 'https://www.maxmind.com/en/geoip-web-services-demo', 'http', 'geoip', 2)
    c1, b1, h1, e1, _, _ = http.request(p1, family, bind, proxy, timeout)
    if e1 or c1 != 200:
        return None, e1 or ('http_' + str(c1))
    m = re.search(r'value="([0-9a-f]+)"\s+name="csrf_token"|name="csrf_token"\s+value="([0-9a-f]+)"', b1)
    cookies = '; '.join(f'{k}={v}' for k, v in _extract_cookies(h1).items())
    if not m or not cookies:
        return None, 'no_demo_token'
    csrf = m.group(1) or m.group(2)
    p2 = P('maxmind', 'MaxMind', 'demo_token', 'https://www.maxmind.com/en/geoip2/demo/token', 'http', 'geoip', 2,
           data=' ', headers=('Cookie: ' + cookies, 'X-CSRF-Token: ' + csrf))
    c2, b2, _, e2, _, _ = http.request(p2, family, bind, proxy, timeout)
    if e2 or c2 not in (200, 201):
        return None, e2 or ('http_' + str(c2))
    tok = at(decode(b2), 'token')
    return (tok, None) if tok else (None, 'no_demo_token')

def _check_google_maps_geolocation(http, family, bind, proxy, timeout, api_key):
    if not api_key or http is None:
        return []
    base_url = 'https://www.googleapis.com/geolocation/v1/geolocate'
    p1 = P('google_maps', 'Google Maps', 'geolocation_api', f'{base_url}?key={api_key}',
           'json', 'service_region', 2, data='{"considerIp":true}', headers=('Content-Type: application/json',))
    c1, b1, _, e1, ms1, _ = http.request(p1, family, bind, proxy, timeout)
    r = classify(replace(p1, url=base_url), family, c1, '', '', error=e1, ms=ms1, effective=None, proxy=bool(proxy), transport='native')
    r['source'] = base_url
    r['effective_url'] = None
    r['source_bind'] = bind or None
    if e1 or c1 != 200:
        if not e1:
            r['error'] = 'http_' + str(c1)
        return [r]
    obj = decode(b1)
    lat = at(obj, 'location.lat')
    lng = at(obj, 'location.lng')
    acc = at(obj, 'accuracy')
    if isinstance(acc, (int, float)):
        r['accuracy_m'] = round(acc)
    if not isinstance(lat, (int, float)) or not isinstance(lng, (int, float)):
        r['error'] = 'coordinates_unavailable'
        return [r]
    p2 = P('google_maps', 'Google Maps', 'reverse_geocode',
           f'https://maps.googleapis.com/maps/api/geocode/json?latlng={lat},{lng}&language=en&key={api_key}',
           'json', 'service_region', 2)
    c2, b2, _, e2, _, _ = http.request(p2, family, bind, proxy, timeout)
    if not e2 and c2 == 200:
        g = decode(b2)
        cc = city = None
        for res in (at(g, 'results') or []):
            for comp in (res.get('address_components') or []):
                types = comp.get('types') or []
                if 'country' in types and not cc:
                    cc = country(comp.get('short_name')) or country(comp.get('long_name'))
                if ('locality' in types or 'administrative_area_level_1' in types) and not city:
                    city = comp.get('long_name')
            if cc and city:
                break
        if cc:
            r.update(country=cc, city=city, status='marker_observed', error=None)
            return [r]
    r['error'] = 'geocode_unavailable'
    return [r]

AI_GROUP_SERVICES = frozenset((
    'chatgpt', 'claude', 'sora', 'gemini', 'aistudio', 'notebooklm', 'grok', 'mistral',
    'copilot', 'qwen', 'perplexity', 'deepseek', 'cursor', 'windsurf', 'midjourney',
    'elevenlabs', 'suno', 'runway', 'manus', 'v0', 'lovable', 'character_ai',
    'huggingface', 'poe', 'meta_ai', 'kimi', 'glm', 'minimax', 'doubao',
))

def run(level, families, bind, proxy, timeout, addresses, emit, progress=None, fixture=None, bind6='', yt_lang='ru', groups=None, services=None, google_maps_key=''):
    if progress is None:
        progress = lambda done, total: None
    selected = [(p, f) for p in CATALOG if p.level <= level for f in families]
    if groups or services:
        gset = set(groups or ())
        sset = set(services or ())
        def keep(p):
            if p.kind == 'egress':
                return True
            if sset and p.service in sset:
                return True
            if not gset:
                return False
            if 'all' in gset:
                return True
            if 'cdn' in gset and p.kind == 'cdn':
                return True
            if 'geoip' in gset and p.kind in ('geoip', 'registry'):
                return True
            if 'ai' in gset and (p.service in AI_GROUP_SERVICES or p.service.endswith(('_api', '_cn'))):
                return True
            if 'availability' in gset and p.kind == 'availability':
                return True
            if 'platforms' in gset and p.kind in ('service_region', 'storefront_region', 'service_edge_geo'):
                return True
            return False
        selected = [(p, f) for p, f in selected if keep(p)]

    egress = [(p, f) for p, f in selected if p.kind == 'egress']
    remaining = [(p, f) for p, f in selected if p.kind != 'egress' and p.method != 'host_edge_trace']
    fallbacks = [(p, f) for p, f in selected if p.method == 'host_edge_trace']
    try:
        http = NativeHTTP() if fixture is None else None
    except (OSError, RuntimeError):
        http = None

    req_cache = {}
    req_lock = threading.Lock()
    force_v4_map = {}

    def safe_execute(p, f):
        try:
            chosen_bind = bind or (bind6 if f == 6 and not proxy else '')
            if f == 6 and p.service == 'ipinfo_exit':
                p = replace(p, url='https://v6.ipinfo.io/json')
            if f == 6 and p.service == 'ipinfo' and p.method == 'explicit_ip':
                p = replace(p, url=p.url.replace('https://ipinfo.io/', 'https://v6.ipinfo.io/'))
            records = execute(
                p, f, http, chosen_bind, proxy, timeout, fixture,
                allow_db_v4=bool(bind6 and not bind),
                force_v4=force_v4_map.get((p.service, p.method), False),
                cache=req_cache, cache_lock=req_lock, yt_lang=yt_lang,
            )
            for r in records:
                r['source_bind'] = chosen_bind or None if r['transport_family'] == f else None
                if r['transport_family'] != f:
                    r['requested_source_bind'] = chosen_bind or None
            return records
        except Exception:
            records = execute(p, f, None, bind, proxy, timeout, fixture={})
            for r in records:
                r.update(error='probe_internal_error', transport='native' if fixture is None else 'fixture')
            return records

    with ThreadPoolExecutor(max_workers=12) as pool:
        initial = list(pool.map(lambda job: safe_execute(*job), egress))
        active_families = {r['ip_version'] for group in initial for r in group if r['status'] == 'ip_observed'}
        if not active_families:
            active_families = {f for f in families if addresses.get(f)}

        allow_geo = not groups or 'all' in groups or 'geoip' in groups
        maxmind_token = None
        if level >= 2 and not proxy and allow_geo:
            if fixture is None and active_families:
                first_fam = 4 if 4 in active_families else next(iter(active_families))
                first_bind = bind or (bind6 if first_fam == 6 else '')
                maxmind_token, _ = _fetch_maxmind_token(http, first_fam, first_bind, proxy, timeout)
            for f in families:
                candidates = [addresses.get(f, '')] + [r['observed_ip'] for group in initial for r in group
                    if r['ip_version'] == f and r['status'] == 'ip_observed' and r['family_verified']]
                valid = []
                for candidate in candidates:
                    try:
                        addr = ipaddress.ip_address(candidate)
                    except (ValueError, TypeError):
                        continue
                    if addr.version == f and addr not in valid:
                        valid.append(addr)
                for addr in valid[:2]:
                    for s, l, u, path, parser, kind, hdrs, fv4 in GEO:
                        label = l + (' · ' + str(addr) if len(valid) > 1 else '')
                        p = P(s, label, 'explicit_ip', u.format(ip=addr), parser, kind, path=path, headers=hdrs)
                        if fv4:
                            force_v4_map[(s, 'explicit_ip')] = True
                        remaining.append((p, f))
                    if maxmind_token:
                        label = 'MaxMind' + (' · ' + str(addr) if len(valid) > 1 else '')
                        p = P('maxmind', label, 'explicit_ip', f'https://geoip.maxmind.com/geoip/v2.1/city/{addr}?demo=1',
                              'json', 'geoip', path='country.iso_code', headers=('Authorization: Bearer ' + maxmind_token,))
                        remaining.append((p, f))

        total = len(egress) + len(remaining) + len(fallbacks)
        progress(len(egress), total)
        results = [None] * len(remaining)
        pending = {pool.submit(safe_execute, p, f): i for i, (p, f) in enumerate(remaining)}
        for done, job in enumerate(as_completed(pending), len(egress) + 1):
            results[pending[job]] = job.result()
            progress(done, total)

        own = {(r['service'], r['ip_version']) for group in results for r in group
               if r['kind'] == 'service_region' and r['country']}
        responding = {(r['service'], r['ip_version']) for group in results for r in group
                      if r['http_status']}
        edge_pending = {}
        edge_results = [None] * len(fallbacks)
        completed = len(egress) + len(remaining)
        for i, (p, f) in enumerate(fallbacks):
            if (p.service, f) in own or (p.service, f) not in responding:
                why = 'own_region_observed' if (p.service, f) in own else 'service_no_http_response'
                edge_results[i] = [classify(p, f, None, '', '', error=why, proxy=bool(proxy), transport='fixture' if fixture is not None else 'native')]
                edge_results[i][0]['source_bind'] = bind or (bind6 if f == 6 and not proxy else None)
                completed += 1
                continue
            edge_pending[pool.submit(safe_execute, p, f)] = i
        progress(completed, total)
        for done, job in enumerate(as_completed(edge_pending), completed + 1):
            edge_results[edge_pending[job]] = job.result()
            progress(done, total)

        extra_records = []
        if fixture is None and http is not None and (not groups or 'all' in groups or 'ai' in groups):
            for f in sorted(active_families):
                g_country = next((r['country'] for group in results for r in group
                                  if r['ip_version'] == f and r['service'] in ('google', 'gemini', 'youtube') and r['kind'] == 'service_region' and r['country']), None)
                if g_country:
                    chosen_bind = bind or (bind6 if f == 6 and not proxy else '')
                    extra_records.extend(_check_gemini_official_lists(http, f, chosen_bind, proxy, timeout, g_country))
        if fixture is None and http is not None and google_maps_key and (not groups or 'all' in groups or 'platforms' in groups):
            for f in sorted(active_families):
                chosen_bind = bind or (bind6 if f == 6 and not proxy else '')
                extra_records.extend(_check_google_maps_geolocation(http, f, chosen_bind, proxy, timeout, google_maps_key))

        intelligence = []
        if level >= 1 and (not groups or 'all' in groups or 'ai' in groups or 'geoip' in groups):
            exits = {}
            for group in results + edge_results:
                for r in group:
                    if (r['service'] in AI_EGRESS and r['kind'] == 'service_edge_geo'
                        and r['status'] == 'marker_observed' and r['observed_ip'] and r['family_verified']):
                        addr = ipaddress.ip_address(r['observed_ip'])
                        if addr.is_global:
                            exits.setdefault((r['ip_version'], addr), set()).add(r['label'])
            for group in initial:
                for r in group:
                    if r['status'] == 'ip_observed' and r['observed_ip'] and r['family_verified']:
                        addr = ipaddress.ip_address(r['observed_ip'])
                        if addr.is_global:
                            exits.setdefault((r['ip_version'], addr), set())
            if not proxy and fixture is None:
                for family in families:
                    try:
                        addr = ipaddress.ip_address(addresses.get(family, ''))
                    except (ValueError, TypeError):
                        continue
                    if addr.version == family and addr.is_global:
                        exits.setdefault((family, addr), set())
            def rate(addr, labels, family):
                records = []
                for provider, title in (('netcoffee', 'Net.Coffee'), ('ipnet', 'ipnet.coffee'), ('ipquery', 'IPQuery')):
                    group = safe_execute(reputation_probe(addr, str(addr) + ' · ' + title, provider), family)
                    for r in group:
                        r['ai_services'] = sorted(labels)
                    records.extend(group)
                    if any(r['status'] == 'reputation_observed' for r in group):
                        break
                return records
            jobs = []
            for family in families:
                targets = [(addr, labels) for (f, addr), labels in exits.items() if f == family][:(1 if level == 1 else 4)]
                jobs.extend(pool.submit(rate, addr, labels, family) for addr, labels in targets)
            for job in as_completed(jobs):
                intelligence.extend(job.result())

    # Annotate per-service no_ipv6 when host has working IPv6 but specific service lacks AAAA/v6.
    v6_up = 6 in active_families
    for records in initial + results + edge_results:
        for r in records:
            if v6_up and r['ip_version'] == 6 and not r['http_status'] and r.get('error'):
                el = r['error'].lower()
                if 'resolve' in el or 'no address' in el or 'connect' in el:
                    r['no_ipv6'] = True
            emit(r)
    for r in extra_records + intelligence:
        emit(r)

def main():
    level, families, bind, proxy, timeout, addr4, addr6, live, *extra = sys.argv[1:]
    fixture_path = os.environ.get('VPS_AUDIT_OFFLINE_FIXTURE')
    fixture = None
    if fixture_path:
        with open(fixture_path, encoding='utf-8') as fp:
            fixture = json.load(fp)
    groups = [g.strip() for g in os.environ.get('VPS_AUDIT_GROUPS', '').split(',') if g.strip()] or None
    services = [s.strip() for s in os.environ.get('VPS_AUDIT_SERVICES', '').split(',') if s.strip()] or None
    yt_lang = os.environ.get('VPS_AUDIT_YT_LANG', 'ru').strip() or 'ru'
    google_maps_key = os.environ.get('VPS_AUDIT_GOOGLE_MAPS_KEY', '').strip()
    frames = '⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
    state = [0]
    def progress(done, total):
        if live == '1':
            width = 16
            fill = done * width // max(total, 1)
            spin = frames[state[0] % len(frames)]
            state[0] += 1
            print(f'\r\033[36m{spin}\033[0m \033[36m{"━" * fill}\033[90m{"─" * (width - fill)}\033[0m {done}/{total} · {done * 100 // max(total, 1)}%', end='', file=sys.stderr, flush=True)
    run(
        int(level), [int(f) for f in families.split()], bind, proxy, int(timeout),
        {4: addr4, 6: addr6},
        lambda r: print(json.dumps(r, ensure_ascii=False, separators=(',', ':'))),
        progress, fixture, bind6=extra[0] if extra else '',
        yt_lang=yt_lang, groups=groups, services=services, google_maps_key=google_maps_key,
    )
    if live == '1':
        print('\r\033[K', end='', file=sys.stderr, flush=True)

if __name__ == '__main__':
    main()
