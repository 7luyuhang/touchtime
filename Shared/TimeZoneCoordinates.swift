//
//  TimeZoneCoordinates.swift
//  touchtime
//
//  Created on 19/10/2025.
//

import Foundation
import CoreLocation

struct TimeZoneCoordinates {
    private static let defaultCoordinate: (latitude: Double, longitude: Double) = (51.5074, -0.1278)

    // Keep timezone coordinates in a static map so we do not rebuild 500+ entries on every lookup.
    private static let coordinatesMap: [String: (latitude: Double, longitude: Double)] = [
            // Americas - North America
            "America/New_York": (40.7128, -74.0060),
            "America/Chicago": (41.8781, -87.6298),
            "America/Denver": (39.7392, -104.9903),
            "America/Los_Angeles": (34.0522, -118.2437),
            "America/Vancouver": (49.2827, -123.1207),
            "America/Toronto": (43.6532, -79.3832),
            "America/Montreal": (45.5017, -73.5673),
            "America/Edmonton": (53.5461, -113.4938),
            "America/Winnipeg": (49.8951, -97.1384),
            "America/Regina": (50.4452, -104.6189),
            "America/Halifax": (44.6488, -63.5752),
            "America/St_Johns": (47.5615, -52.7126),
            "America/Atikokan": (48.7597, -91.6217),
            "America/Blanc-Sablon": (51.4167, -57.1170),
            "America/Cambridge_Bay": (69.1169, -105.0597),
            "America/Creston": (49.0977, -116.5167),
            "America/Dawson": (64.0600, -139.4320),
            "America/Dawson_Creek": (55.7596, -120.2377),
            "America/Fort_Nelson": (58.8050, -122.7003),
            "America/Glace_Bay": (46.1969, -59.9570),
            "America/Godthab": (64.1814, -51.6941),  // Nuuk old name
            "America/Goose_Bay": (53.3192, -60.4258),
            "America/Inuvik": (68.3607, -133.7230),
            "America/Iqaluit": (63.7467, -68.5170),
            "America/Moncton": (46.0878, -64.7782),
            "America/Nipigon": (49.0156, -88.2683),
            "America/Nuuk": (64.1814, -51.6941),
            "America/Pangnirtung": (66.1451, -65.7125),
            "America/Rainy_River": (48.7210, -94.5694),
            "America/Rankin_Inlet": (62.8089, -92.0896),
            "America/Resolute": (74.6973, -94.8297),
            "America/Swift_Current": (50.2881, -107.7939),
            "America/Thunder_Bay": (48.3809, -89.2477),
            "America/Whitehorse": (60.7212, -135.0568),
            "America/Yellowknife": (62.4540, -114.3718),
            "America/Anchorage": (61.2181, -149.9003),
            "America/Phoenix": (33.4484, -112.0740),
            "America/Detroit": (42.3314, -83.0458),
            "America/Miami": (25.7617, -80.1918),
            "America/Boston": (42.3601, -71.0589),
            "America/Seattle": (47.6062, -122.3321),
            "America/Indianapolis": (39.7684, -86.1581),
            "America/Juneau": (58.3019, -134.4197),
            "America/Nome": (64.5011, -165.4064),
            "America/Adak": (51.8800, -176.6581),
            "America/Yakutat": (59.5469, -139.7272),
            "America/Sitka": (57.0531, -135.3300),
            "America/Metlakatla": (55.1291, -131.5721),
            "America/Boise": (43.6187, -116.2146),
            "America/Indiana/Indianapolis": (39.7684, -86.1581),
            "America/Indiana/Knox": (41.2959, -86.6250),
            "America/Indiana/Marengo": (38.3756, -86.3447),
            "America/Indiana/Petersburg": (38.4920, -87.2789),
            "America/Indiana/Tell_City": (37.9514, -86.7611),
            "America/Indiana/Vevay": (38.7478, -85.0672),
            "America/Indiana/Vincennes": (38.6773, -87.5286),
            "America/Indiana/Winamac": (41.0514, -86.6031),
            "America/Kentucky/Louisville": (38.2527, -85.7585),
            "America/Kentucky/Monticello": (36.8298, -84.8491),
            "America/Menominee": (45.1078, -87.6142),
            "America/North_Dakota/Beulah": (47.2631, -101.7780),
            "America/North_Dakota/Center": (47.1164, -101.2996),
            "America/North_Dakota/New_Salem": (46.8450, -101.4113),
            "America/Shiprock": (36.7856, -108.6869),  // Same as Navajo
            
            // Americas - Mexico & Central America
            "America/Mexico_City": (19.4326, -99.1332),
            "America/Cancun": (21.1619, -86.8515),
            "America/Tijuana": (32.5149, -117.0382),
            "America/Monterrey": (25.6866, -100.3161),
            "America/Mazatlan": (23.2329, -106.4062),
            "America/Chihuahua": (28.6353, -106.0889),
            "America/Hermosillo": (29.0729, -110.9559),
            "America/Merida": (20.9674, -89.5926),
            "America/Bahia_Banderas": (20.8085, -105.2542),
            "America/Ciudad_Juarez": (31.7619, -106.4850),
            "America/Matamoros": (25.8690, -97.5027),
            "America/Ojinaga": (29.5671, -104.4163),
            "America/Santa_Isabel": (31.6904, -106.4245),  // Alternative for Tijuana
            "America/Guatemala": (14.6349, -90.5069),
            "America/Belize": (17.5046, -88.1962),
            "America/El_Salvador": (13.6929, -89.2182),
            "America/Tegucigalpa": (14.0723, -87.1921),
            "America/Managua": (12.1150, -86.2362),
            "America/Costa_Rica": (9.9281, -84.0907),
            "America/Panama": (8.9824, -79.5199),
            
            // Americas - Caribbean
            "America/Havana": (23.1136, -82.3666),
            "America/Nassau": (25.0480, -77.3554),
            "America/Jamaica": (18.1096, -77.2975),
            "America/Port-au-Prince": (18.5944, -72.3074),
            "America/Santo_Domingo": (18.4861, -69.9312),
            "America/Puerto_Rico": (18.2208, -66.5901),
            "America/Barbados": (13.1939, -59.5432),
            "America/Martinique": (14.6415, -61.0242),
            "America/Grand_Turk": (21.4675, -71.1389),
            "America/Grenada": (12.1165, -61.6790),
            "America/Guadeloupe": (16.2650, -61.5510),
            "America/Aruba": (12.5211, -69.9683),
            "America/Curacao": (12.1696, -68.9900),
            "America/Anguilla": (18.2206, -63.0686),
            "America/Antigua": (17.0608, -61.7964),
            "America/Cayman": (19.3133, -81.2546),
            "America/Dominica": (15.4150, -61.3710),
            "America/Kralendijk": (12.1443, -68.2655),  // Bonaire
            "America/Lower_Princes": (18.0514, -63.0479),  // Sint Maarten
            "America/Marigot": (18.0731, -63.0822),  // Saint Martin
            "America/Miquelon": (46.8852, -56.3159),
            "America/Montserrat": (16.7425, -62.1874),
            "America/Port_of_Spain": (10.6603, -61.5086),
            "America/St_Barthelemy": (17.9000, -62.8333),
            "America/St_Kitts": (17.3578, -62.7830),
            "America/St_Lucia": (13.9094, -60.9789),
            "America/St_Thomas": (18.3381, -64.8941),
            "America/St_Vincent": (13.2528, -61.1971),
            "America/Tortola": (18.4286, -64.6185),
            "America/Danmarkshavn": (76.7672, -18.6675),  // Greenland
            "America/Scoresbysund": (70.4850, -21.9625),  // Greenland
            "America/Thule": (76.5664, -68.7039),  // Greenland
            
            // Americas - South America
            "America/Sao_Paulo": (-23.5505, -46.6333),
            "America/Buenos_Aires": (-34.6037, -58.3816),
            "America/Santiago": (-33.4489, -70.6693),
            "America/Lima": (-12.0464, -77.0428),
            "America/Bogota": (4.7110, -74.0721),
            "America/Caracas": (10.4806, -66.9036),
            "America/La_Paz": (-16.4897, -68.1193),
            "America/Asuncion": (-25.2637, -57.5759),
            "America/Montevideo": (-34.9011, -56.1645),
            "America/Guayaquil": (-2.1710, -79.9224),
            "America/Cayenne": (4.9227, -52.3269),
            "America/Paramaribo": (5.8520, -55.2038),
            "America/Guyana": (6.8013, -58.1551),
            "America/Rio_Branco": (-9.9754, -67.8250),
            "America/Manaus": (-3.1190, -60.0217),
            "America/Fortaleza": (-3.7172, -38.5434),
            "America/Recife": (-8.0476, -34.8770),
            "America/Belem": (-1.4558, -48.4902),
            "America/Maceio": (-9.6658, -35.7353),
            "America/Bahia": (-12.9714, -38.5014),
            "America/Campo_Grande": (-20.4697, -54.6201),
            "America/Cuiaba": (-15.5989, -56.0949),
            "America/Porto_Velho": (-8.7612, -63.9039),
            "America/Boa_Vista": (2.8197, -60.6733),
            "America/Santarem": (-2.4406, -54.7009),
            "America/Noronha": (-3.8538, -32.4240),
            "America/Argentina/Buenos_Aires": (-34.6037, -58.3816),
            "America/Argentina/Cordoba": (-31.4201, -64.1888),
            "America/Argentina/Mendoza": (-32.8895, -68.8458),
            "America/Argentina/Ushuaia": (-54.8019, -68.3029),
            "America/Argentina/Catamarca": (-28.4696, -65.7852),
            "America/Argentina/Jujuy": (-24.1858, -65.2995),
            "America/Argentina/La_Rioja": (-29.4135, -66.8559),
            "America/Argentina/Rio_Gallegos": (-51.6226, -69.2181),
            "America/Argentina/Salta": (-24.7821, -65.4232),
            "America/Argentina/San_Juan": (-31.5351, -68.5386),
            "America/Argentina/San_Luis": (-33.3017, -66.3378),
            "America/Argentina/Tucuman": (-26.8241, -65.2226),
            "America/Araguaina": (-7.1911, -48.2074),
            "America/Coyhaique": (-45.5752, -72.0662),  // Chile
            "America/Eirunepe": (-6.6608, -69.8739),
            "America/Punta_Arenas": (-53.1638, -70.9171),
            
            // Europe
            "Europe/London": (51.5074, -0.1278),
            "Europe/Dublin": (53.3498, -6.2603),
            "Europe/Belfast": (54.5973, -5.9301),
            "Europe/Edinburgh": (55.9533, -3.1883),
            "Europe/Isle_of_Man": (54.2361, -4.5481),
            "Europe/Jersey": (49.2144, -2.1313),
            "Europe/Guernsey": (49.4657, -2.5853),
            "Europe/Paris": (48.8566, 2.3522),
            "Europe/Berlin": (52.5200, 13.4050),
            "Europe/Madrid": (40.4168, -3.7038),
            "Europe/Rome": (41.9028, 12.4964),
            "Europe/Amsterdam": (52.3676, 4.9041),
            "Europe/Brussels": (50.8503, 4.3517),
            "Europe/Vienna": (48.2082, 16.3738),
            "Europe/Zurich": (47.3769, 8.5417),
            "Europe/Stockholm": (59.3293, 18.0686),
            "Europe/Oslo": (59.9139, 10.7522),
            "Europe/Copenhagen": (55.6761, 12.5683),
            "Europe/Helsinki": (60.1699, 24.9384),
            "Europe/Tallinn": (59.4370, 24.7536),
            "Europe/Riga": (56.9496, 24.1052),
            "Europe/Vilnius": (54.6872, 25.2797),
            "Europe/Warsaw": (52.2297, 21.0122),
            "Europe/Prague": (50.0755, 14.4378),
            "Europe/Budapest": (47.4979, 19.0402),
            "Europe/Bratislava": (48.1486, 17.1077),
            "Europe/Ljubljana": (46.0569, 14.5058),
            "Europe/Zagreb": (45.8150, 15.9819),
            "Europe/Belgrade": (44.7866, 20.4489),
            "Europe/Sarajevo": (43.8563, 18.4131),
            "Europe/Podgorica": (42.4304, 19.2594),
            "Europe/Skopje": (41.9973, 21.4280),
            "Europe/Tirana": (41.3275, 19.8187),
            "Europe/Sofia": (42.6977, 23.3219),
            "Europe/Bucharest": (44.4268, 26.1025),
            "Europe/Chisinau": (47.0105, 28.8638),
            "Europe/Kiev": (50.4501, 30.5234),
            "Europe/Minsk": (53.9045, 27.5615),
            "Europe/Moscow": (55.7558, 37.6173),
            "Europe/Athens": (37.9838, 23.7275),
            "Europe/Istanbul": (41.0082, 28.9784),
            "Europe/Lisbon": (38.7223, -9.1393),
            "Europe/Luxembourg": (49.6116, 6.1319),
            "Europe/Monaco": (43.7384, 7.4246),
            "Europe/Malta": (35.8989, 14.5146),
            "Europe/Andorra": (42.5063, 1.5218),
            "Europe/Vatican": (41.9029, 12.4534),
            "Europe/San_Marino": (43.9424, 12.4578),
            "Europe/Vaduz": (47.1410, 9.5209),
            "Europe/Reykjavik": (64.1466, -21.9426),
            "Europe/Kaliningrad": (54.7104, 20.4522),
            "Europe/Samara": (53.2415, 50.2213),
            "Europe/Volgograd": (48.7080, 44.5133),
            "Europe/Simferopol": (44.9521, 34.1024),
            "Europe/Zaporozhye": (47.8388, 35.1396),
            "Europe/Uzhgorod": (48.6208, 22.2879),
            "Europe/Mariehamn": (60.0969, 19.9348),
            "Europe/Gibraltar": (36.1408, -5.3536),
            "Europe/Astrakhan": (46.3497, 48.0408),
            "Europe/Busingen": (47.6969, 8.6894),
            "Europe/Kirov": (58.6035, 49.6679),
            "Europe/Kyiv": (50.4501, 30.5234),  // Same as Kiev
            "Europe/Saratov": (51.5339, 46.0342),
            "Europe/Tirane": (41.3275, 19.8187),  // Same as Tirana
            "Europe/Ulyanovsk": (54.3181, 48.3837),
            
            // Asia - Middle East
            "Asia/Dubai": (25.2048, 55.2708),
            "Asia/Abu_Dhabi": (24.4539, 54.3773),
            "Asia/Riyadh": (24.7136, 46.6753),
            "Asia/Kuwait": (29.3759, 47.9774),
            "Asia/Bahrain": (26.2285, 50.5860),
            "Asia/Qatar": (25.2854, 51.5310),
            "Asia/Muscat": (23.5880, 58.3829),
            "Asia/Aden": (12.7855, 45.0187),
            "Asia/Baghdad": (33.3152, 44.3661),
            "Asia/Tehran": (35.6892, 51.3890),
            "Asia/Jerusalem": (31.7683, 35.2137),
            "Asia/Tel_Aviv": (32.0853, 34.7818),
            "Asia/Beirut": (33.8938, 35.5018),
            "Asia/Damascus": (33.5138, 36.2765),
            "Asia/Amman": (31.9454, 35.9284),
            "Asia/Nicosia": (35.1856, 33.3823),
            "Asia/Ankara": (39.9334, 32.8597),
            "Asia/Yerevan": (40.1792, 44.4991),
            "Asia/Tbilisi": (41.7151, 44.8271),
            "Asia/Baku": (40.4093, 49.8671),
            "Asia/Famagusta": (35.1264, 33.9390),  // Cyprus
            "Asia/Gaza": (31.5017, 34.4668),
            "Asia/Hebron": (31.5326, 35.0998),
            "Asia/Atyrau": (47.1167, 51.8833),  // Kazakhstan
            "Asia/Qostanay": (53.2144, 63.6246),  // Kazakhstan
            
            // Asia - South Asia
            "Asia/Karachi": (24.8607, 67.0011),
            "Asia/Islamabad": (33.7294, 73.0931),
            "Asia/Lahore": (31.5497, 74.3436),
            "Asia/Mumbai": (19.0760, 72.8777),
            "Asia/Delhi": (28.6139, 77.2090),
            "Asia/Kolkata": (22.5726, 88.3639),
            "Asia/Calcutta": (22.5726, 88.3639),
            "Asia/Chennai": (13.0827, 80.2707),
            "Asia/Bangalore": (12.9716, 77.5946),
            "Asia/Hyderabad": (17.3850, 78.4867),
            "Asia/Dhaka": (23.8103, 90.4125),
            "Asia/Colombo": (6.9271, 79.8612),
            "Asia/Kathmandu": (27.7172, 85.3240),
            "Asia/Katmandu": (27.7172, 85.3240),  // Alternative spelling
            "Asia/Thimphu": (27.4728, 89.6393),
            "Asia/Kabul": (34.5553, 69.2075),
            
            // Asia - Southeast Asia
            "Asia/Bangkok": (13.7563, 100.5018),
            "Asia/Yangon": (16.8661, 96.1951),
            "Asia/Rangoon": (16.8661, 96.1951),
            "Asia/Phnom_Penh": (11.5564, 104.9282),
            "Asia/Vientiane": (17.9757, 102.6331),
            "Asia/Ho_Chi_Minh": (10.8231, 106.6297),
            "Asia/Saigon": (10.8231, 106.6297),
            "Asia/Hanoi": (21.0285, 105.8542),
            "Asia/Singapore": (1.3521, 103.8198),
            "Asia/Kuala_Lumpur": (3.1390, 101.6869),
            "Asia/Kuching": (1.5533, 110.3592),
            "Asia/Jakarta": (-6.2088, 106.8456),
            "Asia/Pontianak": (-0.0263, 109.3425),
            "Asia/Makassar": (-5.1477, 119.4327),
            "Asia/Jayapura": (-2.5916, 140.6689),
            "Asia/Manila": (14.5995, 120.9842),
            "Asia/Brunei": (4.5353, 114.7277),
            "Asia/Dili": (-8.5569, 125.5603),
            
            // Asia - East Asia
            "Asia/Shanghai": (31.2304, 121.4737),
            "Asia/Beijing": (39.9042, 116.4074),
            "Asia/Chongqing": (29.4316, 106.9123),
            "Asia/Harbin": (45.8038, 126.5350),
            "Asia/Urumqi": (43.8256, 87.6168),
            "Asia/Kashgar": (39.4704, 75.9895),
            "Asia/Hong_Kong": (22.3193, 114.1694),
            "Asia/Macau": (22.1987, 113.5439),
            "Asia/Taipei": (25.0330, 121.5654),
            "Asia/Tokyo": (35.6762, 139.6503),
            "Asia/Osaka": (34.6937, 135.5023),
            "Asia/Sapporo": (43.0642, 141.3469),
            "Asia/Seoul": (37.5665, 126.9780),
            "Asia/Pyongyang": (39.0392, 125.7625),
            "Asia/Ulaanbaatar": (47.8864, 106.9057),
            "Asia/Hovd": (48.0052, 91.6419),
            "Asia/Choibalsan": (48.0956, 114.5350),
            
            // Asia - Central Asia
            "Asia/Almaty": (43.2220, 76.8512),
            "Asia/Qyzylorda": (44.8479, 65.5090),
            "Asia/Aqtobe": (50.2839, 57.1670),
            "Asia/Aqtau": (43.6350, 51.1605),
            "Asia/Oral": (51.2333, 51.3667),
            "Asia/Bishkek": (42.8746, 74.5698),
            "Asia/Tashkent": (41.2995, 69.2401),
            "Asia/Samarkand": (39.6542, 66.9597),
            "Asia/Dushanbe": (38.5358, 68.7791),
            "Asia/Ashgabat": (37.9601, 58.3261),
            
            // Asia - Siberia & Russian Far East
            "Asia/Yekaterinburg": (56.8389, 60.6057),
            "Asia/Omsk": (54.9885, 73.3242),
            "Asia/Novosibirsk": (55.0084, 82.9357),
            "Asia/Barnaul": (53.3481, 83.7799),
            "Asia/Novokuznetsk": (53.7557, 87.1099),
            "Asia/Krasnoyarsk": (56.0153, 92.8932),
            "Asia/Irkutsk": (52.2870, 104.3050),
            "Asia/Chita": (52.0340, 113.5550),
            "Asia/Yakutsk": (62.0355, 129.6755),
            "Asia/Khandyga": (62.6564, 135.5540),
            "Asia/Vladivostok": (43.1056, 131.8735),
            "Asia/Sakhalin": (46.9651, 142.7360),
            "Asia/Ust-Nera": (64.5603, 143.2270),
            "Asia/Magadan": (59.5681, 150.8085),
            "Asia/Srednekolymsk": (67.4645, 153.7075),
            "Asia/Kamchatka": (53.0167, 158.6500),
            "Asia/Anadyr": (64.7334, 177.4968),
            "Asia/Tomsk": (56.5010, 84.9744),
            
            // Africa - North Africa
            "Africa/Cairo": (30.0444, 31.2357),
            "Africa/Alexandria": (31.2001, 29.9187),
            "Africa/Tripoli": (32.8872, 13.1913),
            "Africa/Tunis": (36.8065, 10.1815),
            "Africa/Algiers": (36.7538, 3.0588),
            "Africa/Casablanca": (33.5731, -7.5898),
            "Africa/El_Aaiun": (27.1536, -13.2033),
            "Africa/Khartoum": (15.5007, 32.5599),
            "Africa/Juba": (4.8517, 31.5825),
            
            // Africa - West Africa
            "Africa/Lagos": (6.5244, 3.3792),
            "Africa/Abuja": (9.0765, 7.3986),
            "Africa/Accra": (5.6037, -0.1870),
            "Africa/Dakar": (14.7167, -17.4677),
            "Africa/Bamako": (12.6392, -8.0029),
            "Africa/Ouagadougou": (12.3714, -1.5197),
            "Africa/Abidjan": (5.3600, -4.0083),
            "Africa/Conakry": (9.6412, -13.5784),
            "Africa/Freetown": (8.4657, -13.2317),
            "Africa/Monrovia": (6.2907, -10.7605),
            "Africa/Bissau": (11.8816, -15.6178),
            "Africa/Niamey": (13.5127, 2.1126),
            "Africa/Nouakchott": (18.0735, -15.9582),
            "Africa/Banjul": (13.4549, -16.5790),
            
            // Africa - Central Africa
            "Africa/Kinshasa": (-4.4419, 15.2663),
            "Africa/Brazzaville": (-4.2634, 15.2429),
            "Africa/Bangui": (4.3947, 18.5582),
            "Africa/Libreville": (0.4162, 9.4673),
            "Africa/Malabo": (3.7504, 8.7371),
            "Africa/Douala": (4.0511, 9.7679),
            "Africa/Ndjamena": (12.1348, 15.0557),
            "Africa/Sao_Tome": (0.3365, 6.7313),
            
            // Africa - East Africa
            "Africa/Nairobi": (-1.2921, 36.8219),
            "Africa/Kampala": (0.3476, 32.5825),
            "Africa/Kigali": (-1.9706, 30.1044),
            "Africa/Bujumbura": (-3.3731, 29.3599),
            "Africa/Dar_es_Salaam": (-6.7924, 39.2083),
            "Africa/Dodoma": (-6.1630, 35.7516),
            "Africa/Addis_Ababa": (8.9806, 38.7578),
            "Africa/Asmara": (15.3229, 38.9251),
            "Africa/Djibouti": (11.8251, 42.5903),
            "Africa/Mogadishu": (2.0469, 45.3182),
            
            // Africa - Southern Africa
            "Africa/Johannesburg": (-26.2041, 28.0473),
            "Africa/Cape_Town": (-33.9249, 18.4241),
            "Africa/Pretoria": (-25.7479, 28.2293),
            "Africa/Durban": (-29.8587, 31.0218),
            "Africa/Maputo": (-25.9692, 32.5732),
            "Africa/Lusaka": (-15.3875, 28.3228),
            "Africa/Harare": (-17.8252, 31.0335),
            "Africa/Gaborone": (-24.6282, 25.9231),
            "Africa/Windhoek": (-22.5609, 17.0658),
            "Africa/Luanda": (-8.8390, 13.2894),
            "Africa/Maseru": (-29.3167, 27.4833),
            "Africa/Mbabane": (-26.3054, 31.1367),
            "Africa/Lilongwe": (-13.9626, 33.7741),
            "Africa/Blantyre": (-15.7667, 35.0168),
            "Africa/Ceuta": (35.8894, -5.3213),
            "Africa/Lome": (6.1375, 1.2123),
            "Africa/Lubumbashi": (-11.6640, 27.4791),
            "Africa/Porto-Novo": (6.4969, 2.6289),
            
            // Indian Ocean Islands
            "Indian/Antananarivo": (-18.8792, 47.5079),
            "Indian/Mauritius": (-20.3484, 57.5522),
            "Indian/Reunion": (-21.1151, 55.5364),
            "Indian/Mayotte": (-12.8275, 45.1662),
            "Indian/Comoro": (-11.6455, 43.3333),
            "Indian/Mahe": (-4.6827, 55.4920),
            "Indian/Maldives": (3.2028, 73.2207),
            "Indian/Chagos": (-6.3434, 71.8765),
            "Indian/Christmas": (-10.4475, 105.6904),
            "Indian/Cocos": (-12.1642, 96.8709),
            "Indian/Kerguelen": (-49.3527, 70.2172),
            
            // Oceania - Australia & New Zealand
            "Australia/Sydney": (-33.8688, 151.2093),
            "Australia/Melbourne": (-37.8136, 144.9631),
            "Australia/Brisbane": (-27.4698, 153.0251),
            "Australia/Perth": (-31.9505, 115.8605),
            "Australia/Adelaide": (-34.9285, 138.6007),
            "Australia/Hobart": (-42.8821, 147.3272),
            "Australia/Darwin": (-12.4634, 130.8456),
            "Australia/Canberra": (-35.2809, 149.1300),
            "Australia/Lord_Howe": (-31.5567, 159.0860),
            "Australia/Broken_Hill": (-31.9539, 141.4539),
            "Australia/Eucla": (-31.6817, 128.8898),
            "Australia/Lindeman": (-20.4500, 149.0333),
            "Australia/Currie": (-39.9333, 143.8667),
            "Pacific/Auckland": (-36.8485, 174.7633),
            "Pacific/Chatham": (-43.9500, -176.5667),
            
            // Pacific Islands
            "Pacific/Fiji": (-18.1416, 178.4419),
            "Pacific/Tongatapu": (-21.1790, -175.1982),
            "Pacific/Apia": (-13.8507, -171.7514),
            "Pacific/Pago_Pago": (-14.2781, -170.7025),
            "Pacific/Port_Moresby": (-9.4438, 147.1803),
            "Pacific/Honiara": (-9.4456, 159.9729),
            "Pacific/Noumea": (-22.2763, 166.4572),
            "Pacific/Efate": (-17.7338, 168.3273),
            "Pacific/Norfolk": (-29.0408, 167.9547),
            "Pacific/Tarawa": (1.3278, 172.9781),
            "Pacific/Majuro": (7.1315, 171.1845),
            "Pacific/Nauru": (-0.5477, 166.9209),
            "Pacific/Funafuti": (-8.5243, 179.1942),
            "Pacific/Guadalcanal": (-9.6100, 160.1500),
            "Pacific/Rarotonga": (-21.2329, -159.7777),
            "Pacific/Niue": (-19.0544, -169.8672),
            "Pacific/Tahiti": (-17.6509, -149.4260),
            "Pacific/Marquesas": (-9.0000, -139.5000),
            "Pacific/Gambier": (-23.1000, -134.9500),
            "Pacific/Pitcairn": (-25.0667, -130.1000),
            "Pacific/Easter": (-27.1127, -109.3497),
            "Pacific/Honolulu": (21.3099, -157.8581),
            "Pacific/Midway": (28.2072, -177.3735),
            "Pacific/Wake": (19.2965, 166.6284),
            "Pacific/Guam": (13.4443, 144.7937),
            "Pacific/Saipan": (15.0979, 145.6739),
            "Pacific/Palau": (7.5150, 134.5825),
            "Pacific/Chuuk": (7.4464, 151.7837),
            "Pacific/Pohnpei": (6.8874, 158.2150),
            "Pacific/Kosrae": (5.3169, 162.9814),
            "Pacific/Kiritimati": (1.8721, -157.3626),
            "Pacific/Enderbury": (-3.1333, -171.0833),
            "Pacific/Fakaofo": (-9.3651, -171.2468),
            "Pacific/Johnston": (16.7295, -169.5332),
            "Pacific/Wallis": (-13.3000, -176.1667),
            "Pacific/Bougainville": (-6.2321, 155.5658),
            "Pacific/Galapagos": (-0.7402, -90.3126),
            "Pacific/Kanton": (-2.8170, -171.7200),
            "Pacific/Kwajalein": (9.1940, 167.4660),
            "Pacific/Ponape": (6.9248, 158.2109),  // Alternative for Pohnpei
            "Pacific/Truk": (7.4464, 151.7837),  // Alternative for Chuuk
            
            // Atlantic Islands
            "Atlantic/Bermuda": (32.3078, -64.7505),
            "Atlantic/Azores": (37.7412, -25.6756),
            "Atlantic/Madeira": (32.6669, -16.9241),
            "Atlantic/Canary": (28.1235, -15.4363),
            "Atlantic/Cape_Verde": (16.0021, -24.0133),
            "Atlantic/Stanley": (-51.6938, -57.8570),
            "Atlantic/South_Georgia": (-54.2806, -36.5080),
            "Atlantic/St_Helena": (-15.9387, -5.7168),
            "Atlantic/Faroe": (62.0079, -6.7906),
            "Atlantic/Reykjavik": (64.1466, -21.9426),
            
            // Arctic
            "Arctic/Longyearbyen": (78.2232, 15.6267),  // Svalbard
            
            // Antarctica
            "Antarctica/McMurdo": (-77.8500, 166.6667),
            "Antarctica/South_Pole": (-90.0000, 0.0000),
            "Antarctica/Rothera": (-67.5681, -68.1306),
            "Antarctica/Palmer": (-64.7742, -64.0542),
            "Antarctica/Mawson": (-67.6028, 62.8731),
            "Antarctica/Davis": (-68.5764, 77.9689),
            "Antarctica/Casey": (-66.2833, 110.5167),
            "Antarctica/Vostok": (-78.4642, 106.8364),
            "Antarctica/Syowa": (-69.0072, 39.5900),
            "Antarctica/DumontDUrville": (-66.6633, 140.0019),
            "Antarctica/Macquarie": (-54.4997, 158.9369),
            "Antarctica/Troll": (-72.0117, 2.5350),
            
            // Special/Other Time Zones
            "UTC": (51.4769, -0.0005),
            "GMT": (51.4769, -0.0005),
            "Etc/GMT": (51.4769, -0.0005),
            "Etc/UTC": (51.4769, -0.0005)
    ]

    // Precompute city-component lookup once for fallback matching.
    // Example: "America/New_York" -> "new_york"
    private static let cityComponentIndex: [String: (latitude: Double, longitude: Double)] = {
        var index: [String: (latitude: Double, longitude: Double)] = [:]

        // Sort keys to keep deterministic "first winner" behavior for duplicate city components.
        for identifier in coordinatesMap.keys.sorted() {
            guard let cityComponent = identifier.split(separator: "/").last else { continue }
            let normalizedComponent = cityComponent.lowercased()
            if index[normalizedComponent] == nil, let coordinates = coordinatesMap[identifier] {
                index[normalizedComponent] = coordinates
            }
        }

        return index
    }()

    private static func wrappedLongitudeDelta(_ from: Double, _ to: Double) -> Double {
        var delta = abs(from - to)
        if delta > 180 {
            delta = 360 - delta
        }
        return delta
    }

    static func nearestTimeZoneIdentifier(to coordinate: CLLocationCoordinate2D) -> String {
        var nearestIdentifier = TimeZone.current.identifier
        var nearestScore = Double.greatestFiniteMagnitude

        for (identifier, coords) in coordinatesMap {
            let latitudeDelta = coords.latitude - coordinate.latitude
            let longitudeDelta = wrappedLongitudeDelta(coords.longitude, coordinate.longitude)
            let score = (latitudeDelta * latitudeDelta) + (longitudeDelta * longitudeDelta)
            if score < nearestScore {
                nearestScore = score
                nearestIdentifier = identifier
            }
        }

        return nearestIdentifier
    }

    /// Where a city is, by its city identifier: a time zone's, for the city
    /// the zone is named after, or a `WorldCities` city's.
    static func getCoordinate(for timeZoneIdentifier: String) -> (latitude: Double, longitude: Double)? {
        // Exact match first.
        if let coords = coordinatesMap[timeZoneIdentifier] {
            return coords
        }

        // A city that shares its time zone with the one the zone is named after.
        if let city = WorldCities.city(for: timeZoneIdentifier) {
            return (city.latitude, city.longitude)
        }

        // One of those this version doesn't list: where its time zone's city is.
        let zoneIdentifier = WorldCities.timeZoneIdentifier(for: timeZoneIdentifier)
        if zoneIdentifier != timeZoneIdentifier, let coords = coordinatesMap[zoneIdentifier] {
            return coords
        }

        // Fallback by city component, e.g. "America/New_York" -> "new_york".
        if let cityComponent = timeZoneIdentifier.split(separator: "/").last {
            let normalizedComponent = cityComponent.lowercased()
            if let coords = cityComponentIndex[normalizedComponent] {
                return coords
            }
        }

        // Default to London if not found.
        return defaultCoordinate
    }
}
