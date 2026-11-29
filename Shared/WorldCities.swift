//
//  WorldCities.swift
//  touchtime
//
//  The cities the list offers besides the ones time zones are named after,
//  and the time zones' own cities it leaves out.
//

import Foundation

/// The cities the list offers besides the ones time zones are named after:
/// San Francisco in America/Los_Angeles, Beijing in Asia/Shanghai.
///
/// A place goes by its city identifier. For the city a time zone is named
/// after, that's the zone's own identifier, as it always was. For one of
/// these it's the zone's identifier and then the city:
/// "America/Los_Angeles/San_Francisco". Coordinates, countries, weather and
/// the maps are looked up by city identifier, so a clock hands them its
/// `cityIdentifier`. Its `timeZoneIdentifier` stays a real time zone, the
/// only one of the two that `TimeZone(identifier:)` takes.
nonisolated enum WorldCities {
    nonisolated struct City: Sendable {
        /// In English: what the city is listed under, and its key in the
        /// string catalog.
        let name: String
        let timeZoneIdentifier: String
        /// ISO 3166-1 alpha-2.
        let countryCode: String
        let latitude: Double
        let longitude: Double
        /// Other names it's searched by.
        let aliases: [String]
        /// The time zone's identifier, then the name with underscores for
        /// its spaces, the way a time zone spells its own city.
        let identifier: String

        init(
            _ name: String,
            _ timeZoneIdentifier: String,
            _ countryCode: String,
            _ latitude: Double,
            _ longitude: Double,
            aliases: [String] = []
        ) {
            self.name = name
            self.timeZoneIdentifier = timeZoneIdentifier
            self.countryCode = countryCode
            self.latitude = latitude
            self.longitude = longitude
            self.aliases = aliases
            identifier = "\(timeZoneIdentifier)/\(name.replacingOccurrences(of: " ", with: "_"))"
        }
    }

    /// The city with this identifier, or nil for a time zone's own city.
    static func city(for cityIdentifier: String) -> City? {
        citiesByIdentifier[cityIdentifier]
    }

    /// The identifier of the time zone a city is in: the city identifier
    /// itself, unless it's one of these cities'.
    static func timeZoneIdentifier(for cityIdentifier: String) -> String {
        if let city = citiesByIdentifier[cityIdentifier] {
            return city.timeZoneIdentifier
        }
        // A city this version doesn't list, saved by one that did: its time
        // zone is still the part ahead of its name.
        guard TimeZone(identifier: cityIdentifier) == nil,
              let separator = cityIdentifier.lastIndex(of: "/") else {
            return cityIdentifier
        }
        let timeZoneIdentifier = String(cityIdentifier[..<separator])
        return TimeZone(identifier: timeZoneIdentifier) == nil ? cityIdentifier : timeZoneIdentifier
    }

    private static let citiesByIdentifier = Dictionary(
        all.map { ($0.identifier, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    /// The time zones the list doesn't offer by their own city: an older
    /// spelling of a city the list has, or a place too small or too empty to
    /// be looked for. Another city in the list keeps the same time as each
    /// of them, and one that's already added works as it did.
    static let unlistedTimeZoneIdentifiers: Set<String> = [
        // An older spelling of a city the list has: Kiev, beside Kyiv
        "Europe/Kiev", "Asia/Katmandu", "Asia/Rangoon",
        "America/Godthab", "Pacific/Ponape", "Pacific/Truk",
        "Pacific/Enderbury",
        // Uninhabited, or home to a few thousand people at most
        "Pacific/Johnston", "Pacific/Midway", "Pacific/Wake",
        "Asia/Khandyga", "Asia/Srednekolymsk", "Asia/Ust-Nera",
        "Europe/Busingen", "America/Fort_Nelson",
        // Towns the time zone database tells apart from a city that keeps
        // the same time now
        "America/Indiana/Knox", "America/Indiana/Marengo", "America/Indiana/Petersburg",
        "America/Indiana/Tell_City", "America/Indiana/Vevay", "America/Indiana/Vincennes",
        "America/Indiana/Winamac", "America/North_Dakota/Beulah", "America/North_Dakota/Center",
        "America/North_Dakota/New_Salem", "America/Kentucky/Monticello", "America/Menominee",
        "America/Shiprock", "America/Metlakatla", "America/Yakutat",
        "America/Sitka", "America/Nome", "America/Atikokan",
        "America/Blanc-Sablon", "America/Cambridge_Bay", "America/Creston",
        "America/Dawson", "America/Dawson_Creek", "America/Glace_Bay",
        "America/Goose_Bay", "America/Inuvik", "America/Nipigon",
        "America/Pangnirtung", "America/Rainy_River", "America/Rankin_Inlet",
        "America/Resolute", "America/Swift_Current", "America/Ojinaga",
        "America/Santa_Isabel", "America/Danmarkshavn", "America/Scoresbysund",
        "America/Thule", "America/Eirunepe", "Australia/Currie",
        "Australia/Lindeman",
    ]

    /// Other names a time zone's own city is searched by, where the list
    /// calls it something else: Kolkata for Asia/Calcutta, a research
    /// station's full name.
    static func otherNames(forTimeZone identifier: String) -> [String] {
        timeZoneCityOtherNames[identifier] ?? []
    }

    private static let timeZoneCityOtherNames: [String: [String]] = [
        "GMT": ["UTC"],
        "Europe/Kyiv": ["Kiev"],
        "Asia/Kathmandu": ["Katmandu"],
        "Asia/Yangon": ["Rangoon"],
        "America/Nuuk": ["Godthab"],
        "Pacific/Pohnpei": ["Ponape"],
        "Pacific/Chuuk": ["Truk"],
        "Europe/Vatican": ["Vatican City"],
        "Europe/Tirane": ["Tirana"],
        "Africa/Asmara": ["Asmera"],
        "Asia/Calcutta": ["Kolkata"],
        "Asia/Macau": ["Macao"],
        "Asia/Ho_Chi_Minh": ["Ho Chi Minh City", "Saigon"],
        "Asia/Aqtau": ["Aktau"],
        "Asia/Qyzylorda": ["Kyzylorda"],
        "America/Argentina/Jujuy": ["San Salvador de Jujuy"],
        "America/Noronha": ["Fernando de Noronha"],
        "America/Dawson": ["Dawson City"],
        "America/Goose_Bay": ["Happy Valley-Goose Bay"],
        "America/Scoresbysund": ["Ittoqqortoormiit"],
        "America/Lower_Princes": ["Lower Prince's Quarter"],
        "Atlantic/Canary": ["Canary Islands"],
        "Australia/Lindeman": ["Lindeman Island"],
        "Australia/Lord_Howe": ["Lord Howe Island"],
        "Pacific/Easter": ["Easter Island"],
        "Pacific/Galapagos": ["Galapagos Islands", "Galápagos Islands"],
        "Pacific/Chatham": ["Chatham Island"],
        "Pacific/Kanton": ["Kanton Island", "Enderbury"],
        "Pacific/Kwajalein": ["Kwajalein Atoll"],
        "Antarctica/South_Pole": ["Amundsen-Scott Station"],
        "Antarctica/Casey": ["Casey Station"],
        "Antarctica/Davis": ["Davis Station"],
        "Antarctica/DumontDUrville": ["Dumont-d'Urville Station"],
        "Antarctica/Macquarie": ["Macquarie Island Station"],
        "Antarctica/Mawson": ["Mawson Station"],
        "Antarctica/McMurdo": ["McMurdo Station"],
        "Antarctica/Palmer": ["Palmer Station"],
        "Antarctica/Rothera": ["Rothera Station"],
        "Antarctica/Syowa": ["Syowa Station"],
        "Antarctica/Vostok": ["Vostok Station"],
    ]

    static let all: [City] = [
        // MARK: United States
        City("Washington, D.C.", "America/New_York", "US", 38.9072, -77.0369, aliases: ["DC", "Washington DC"]),
        City("Boston", "America/New_York", "US", 42.3601, -71.0589),
        City("Miami", "America/New_York", "US", 25.7617, -80.1918),
        City("Atlanta", "America/New_York", "US", 33.7490, -84.3880),
        City("Philadelphia", "America/New_York", "US", 39.9526, -75.1652),
        City("Orlando", "America/New_York", "US", 28.5383, -81.3792),
        City("Charlotte", "America/New_York", "US", 35.2271, -80.8431),
        City("Pittsburgh", "America/New_York", "US", 40.4406, -79.9959),
        City("Baltimore", "America/New_York", "US", 39.2904, -76.6122),
        City("Tampa", "America/New_York", "US", 27.9506, -82.4572),
        City("Cleveland", "America/New_York", "US", 41.4993, -81.6944),
        City("Columbus", "America/New_York", "US", 39.9612, -82.9988),
        City("Cincinnati", "America/New_York", "US", 39.1031, -84.5120),
        City("Raleigh", "America/New_York", "US", 35.7796, -78.6382),
        City("Jacksonville", "America/New_York", "US", 30.3322, -81.6557),
        City("Buffalo", "America/New_York", "US", 42.8864, -78.8784),
        City("Houston", "America/Chicago", "US", 29.7604, -95.3698),
        City("Dallas", "America/Chicago", "US", 32.7767, -96.7970),
        City("Austin", "America/Chicago", "US", 30.2672, -97.7431),
        City("San Antonio", "America/Chicago", "US", 29.4241, -98.4936),
        City("Minneapolis", "America/Chicago", "US", 44.9778, -93.2650),
        City("New Orleans", "America/Chicago", "US", 29.9511, -90.0715),
        City("Nashville", "America/Chicago", "US", 36.1627, -86.7816),
        City("St. Louis", "America/Chicago", "US", 38.6270, -90.1994, aliases: ["Saint Louis", "St Louis"]),
        City("Kansas City", "America/Chicago", "US", 39.0997, -94.5786),
        City("Milwaukee", "America/Chicago", "US", 43.0389, -87.9065),
        City("Memphis", "America/Chicago", "US", 35.1495, -90.0490),
        City("Oklahoma City", "America/Chicago", "US", 35.4676, -97.5164),
        City("Salt Lake City", "America/Denver", "US", 40.7608, -111.8910),
        City("Albuquerque", "America/Denver", "US", 35.0844, -106.6504),
        City("San Francisco", "America/Los_Angeles", "US", 37.7749, -122.4194, aliases: ["SF"]),
        City("Seattle", "America/Los_Angeles", "US", 47.6062, -122.3321),
        City("San Diego", "America/Los_Angeles", "US", 32.7157, -117.1611),
        City("San Jose", "America/Los_Angeles", "US", 37.3382, -121.8863),
        City("Las Vegas", "America/Los_Angeles", "US", 36.1699, -115.1398),
        City("Portland", "America/Los_Angeles", "US", 45.5152, -122.6784),
        City("Sacramento", "America/Los_Angeles", "US", 38.5816, -121.4944),
        City("Cupertino", "America/Los_Angeles", "US", 37.3230, -122.0322),
        City("Palo Alto", "America/Los_Angeles", "US", 37.4419, -122.1430),
        City("Mountain View", "America/Los_Angeles", "US", 37.3861, -122.0839),
        City("Sunnyvale", "America/Los_Angeles", "US", 37.3688, -122.0363),
        City("Santa Clara", "America/Los_Angeles", "US", 37.3541, -121.9552),
        City("Menlo Park", "America/Los_Angeles", "US", 37.4530, -122.1817),
        City("Redwood City", "America/Los_Angeles", "US", 37.4852, -122.2364),
        City("San Mateo", "America/Los_Angeles", "US", 37.5630, -122.3255),
        City("San Carlos", "America/Los_Angeles", "US", 37.5072, -122.2605),
        City("Foster City", "America/Los_Angeles", "US", 37.5585, -122.2711),
        City("Burlingame", "America/Los_Angeles", "US", 37.5841, -122.3660),
        City("San Bruno", "America/Los_Angeles", "US", 37.6305, -122.4111),
        City("Daly City", "America/Los_Angeles", "US", 37.6879, -122.4702),
        City("Pacifica", "America/Los_Angeles", "US", 37.6138, -122.4869),
        City("Los Altos", "America/Los_Angeles", "US", 37.3852, -122.1141),
        City("Los Gatos", "America/Los_Angeles", "US", 37.2358, -121.9624),
        City("Fremont", "America/Los_Angeles", "US", 37.5485, -121.9886),
        City("Pleasanton", "America/Los_Angeles", "US", 37.6624, -121.8747),
        City("San Ramon", "America/Los_Angeles", "US", 37.7799, -121.9780),
        City("Walnut Creek", "America/Los_Angeles", "US", 37.9101, -122.0652),
        City("San Leandro", "America/Los_Angeles", "US", 37.7249, -122.1561),
        City("Oakland", "America/Los_Angeles", "US", 37.8044, -122.2712),
        City("Berkeley", "America/Los_Angeles", "US", 37.8715, -122.2730),
        City("San Pablo", "America/Los_Angeles", "US", 37.9621, -122.3455),
        City("Vallejo", "America/Los_Angeles", "US", 38.1041, -122.2566),
        City("Benicia", "America/Los_Angeles", "US", 38.0494, -122.1586),
        City("San Rafael", "America/Los_Angeles", "US", 37.9735, -122.5311),
        City("Novato", "America/Los_Angeles", "US", 38.1074, -122.5697),
        City("Petaluma", "America/Los_Angeles", "US", 38.2324, -122.6367),
        City("Napa", "America/Los_Angeles", "US", 38.2975, -122.2869),
        City("Healdsburg", "America/Los_Angeles", "US", 38.6105, -122.8692),
        City("Santa Cruz", "America/Los_Angeles", "US", 36.9741, -122.0308),
        City("Monterey", "America/Los_Angeles", "US", 36.6002, -121.8947),
        City("Acton", "America/New_York", "US", 42.4851, -71.4328),
        City("Berkeley Heights", "America/New_York", "US", 40.6765, -74.4300),
        City("Blacksburg", "America/New_York", "US", 37.2296, -80.4139),
        City("Decatur", "America/New_York", "US", 33.7748, -84.2963),
        City("Knoxville", "America/New_York", "US", 35.9606, -83.9207),
        City("Montpelier", "America/New_York", "US", 44.2601, -72.5754),
        City("Green Bay", "America/Chicago", "US", 44.5133, -88.0133),
        City("Little Rock", "America/Chicago", "US", 34.7465, -92.2896),
        City("Madison", "America/Chicago", "US", 43.0731, -89.4012),
        City("Milbank", "America/Chicago", "US", 45.2191, -96.6356),
        City("Omaha", "America/Chicago", "US", 41.2565, -95.9345),
        City("Sioux Falls", "America/Chicago", "US", 43.5446, -96.7311),
        City("El Paso", "America/Denver", "US", 31.7619, -106.4850),

        // MARK: Canada
        City("Ottawa", "America/Toronto", "CA", 45.4215, -75.6972),
        City("Quebec City", "America/Toronto", "CA", 46.8139, -71.2080),
        City("Calgary", "America/Edmonton", "CA", 51.0447, -114.0719),
        City("Victoria", "America/Vancouver", "CA", 48.4284, -123.3656),
        City("Saskatoon", "America/Regina", "CA", 52.1332, -106.6700),
        City("Fort St. John", "America/Dawson_Creek", "CA", 56.2465, -120.8476),

        // MARK: Mexico, Central America & Caribbean
        City("Guadalajara", "America/Mexico_City", "MX", 20.6597, -103.3496),
        City("Guatemala City", "America/Guatemala", "GT", 14.6349, -90.5069),
        City("San Salvador", "America/El_Salvador", "SV", 13.6929, -89.2182),
        City("Panama City", "America/Panama", "PA", 8.9824, -79.5199),
        City("Kingston", "America/Jamaica", "JM", 17.9712, -76.7936),
        City("San Juan", "America/Puerto_Rico", "PR", 18.4655, -66.1057),
        City("Bridgetown", "America/Barbados", "BB", 13.1132, -59.5988),
        City("Acapulco", "America/Mexico_City", "MX", 16.8531, -99.8237),
        City("Aguascalientes", "America/Mexico_City", "MX", 21.8853, -102.2916),
        City("Cuernavaca", "America/Mexico_City", "MX", 18.9242, -99.2216),
        City("Guanajuato", "America/Mexico_City", "MX", 21.0190, -101.2574),
        City("Leon", "America/Mexico_City", "MX", 21.1221, -101.6822, aliases: ["León"]),
        City("Puebla", "America/Mexico_City", "MX", 19.0414, -98.2063),
        City("Puerto Vallarta", "America/Mexico_City", "MX", 20.6534, -105.2253),
        City("Queretaro", "America/Mexico_City", "MX", 20.5888, -100.3899, aliases: ["Querétaro"]),
        City("San Luis Potosi", "America/Mexico_City", "MX", 22.1565, -100.9855, aliases: ["San Luis Potosí"]),
        City("Toluca", "America/Mexico_City", "MX", 19.2826, -99.6557),
        City("Torreon", "America/Monterrey", "MX", 25.5428, -103.4068, aliases: ["Torreón"]),
        City("Mexicali", "America/Tijuana", "MX", 32.6245, -115.4523),
        City("Belize City", "America/Belize", "BZ", 17.5046, -88.1962),
        City("San José", "America/Costa_Rica", "CR", 9.9281, -84.0907, aliases: ["San Jose"]),
        City("Hamilton", "Atlantic/Bermuda", "BM", 32.2949, -64.7814),
        City("George Town", "America/Cayman", "KY", 19.2866, -81.3744),
        City("Cockburn Town", "America/Grand_Turk", "TC", 21.4612, -71.1419),
        City("Charlotte Amalie", "America/St_Thomas", "VI", 18.3419, -64.9307),
        City("Christiansted", "America/St_Thomas", "VI", 17.7466, -64.7032),
        City("Road Town", "America/Tortola", "VG", 18.4286, -64.6185),
        City("The Valley", "America/Anguilla", "AI", 18.2170, -63.0578),
        City("Gustavia", "America/St_Barthelemy", "BL", 17.8962, -62.8498),
        City("Basseterre", "America/St_Kitts", "KN", 17.3026, -62.7177),
        City("Saint John's", "America/Antigua", "AG", 17.1274, -61.8468, aliases: ["St John's", "St. John's"]),
        City("Plymouth", "America/Montserrat", "MS", 16.7056, -62.2126),
        City("Basse-Terre", "America/Guadeloupe", "GP", 15.9958, -61.7292),
        City("Roseau", "America/Dominica", "DM", 15.3092, -61.3794),
        City("Fort-de-France", "America/Martinique", "MQ", 14.6161, -61.0588),
        City("Castries", "America/St_Lucia", "LC", 14.0101, -60.9875),
        City("Kingstown", "America/St_Vincent", "VC", 13.1600, -61.2248),
        City("St. George's", "America/Grenada", "GD", 12.0561, -61.7488, aliases: ["St. Georges"]),
        City("Oranjestad", "America/Aruba", "AW", 12.5092, -70.0086),
        City("Willemstad", "America/Curacao", "CW", 12.1224, -68.8824),

        // MARK: South America
        City("Rio de Janeiro", "America/Sao_Paulo", "BR", -22.9068, -43.1729),
        City("Brasilia", "America/Sao_Paulo", "BR", -15.7939, -47.8828),
        City("Belo Horizonte", "America/Sao_Paulo", "BR", -19.9167, -43.9345),
        City("Curitiba", "America/Sao_Paulo", "BR", -25.4284, -49.2733),
        City("Porto Alegre", "America/Sao_Paulo", "BR", -30.0346, -51.2177),
        City("Salvador", "America/Bahia", "BR", -12.9777, -38.5016),
        City("Medellin", "America/Bogota", "CO", 6.2442, -75.5812),
        City("Cali", "America/Bogota", "CO", 3.4516, -76.5320),
        City("Cartagena", "America/Bogota", "CO", 10.3910, -75.4794),
        City("Quito", "America/Guayaquil", "EC", -0.1807, -78.4678),
        City("Cusco", "America/Lima", "PE", -13.5320, -71.9675),
        City("Valparaiso", "America/Santiago", "CL", -33.0472, -71.6127),
        City("Sucre", "America/La_Paz", "BO", -19.0196, -65.2619),
        City("Georgetown", "America/Guyana", "GY", 6.8013, -58.1551),

        // MARK: United Kingdom & Ireland
        City("Manchester", "Europe/London", "GB", 53.4808, -2.2426),
        City("Birmingham", "Europe/London", "GB", 52.4862, -1.8904),
        City("Edinburgh", "Europe/London", "GB", 55.9533, -3.1883),
        City("Glasgow", "Europe/London", "GB", 55.8642, -4.2518),
        City("Liverpool", "Europe/London", "GB", 53.4084, -2.9916),
        City("Belfast", "Europe/London", "GB", 54.5973, -5.9301),
        City("Cardiff", "Europe/London", "GB", 51.4816, -3.1791),
        City("Leeds", "Europe/London", "GB", 53.8008, -1.5491),
        City("Bristol", "Europe/London", "GB", 51.4545, -2.5879),
        City("Oxford", "Europe/London", "GB", 51.7520, -1.2577),
        City("Cambridge", "Europe/London", "GB", 52.2053, 0.1218),
        City("Cork", "Europe/Dublin", "IE", 51.8985, -8.4756),
        City("Douglas", "Europe/Isle_of_Man", "IM", 54.1523, -4.4861),
        City("St. Helier", "Europe/Jersey", "JE", 49.1880, -2.1049),
        City("Saint Peter Port", "Europe/Guernsey", "GG", 49.4555, -2.5368),

        // MARK: France
        City("Lyon", "Europe/Paris", "FR", 45.7640, 4.8357),
        City("Marseille", "Europe/Paris", "FR", 43.2965, 5.3698),
        City("Nice", "Europe/Paris", "FR", 43.7102, 7.2620),
        City("Toulouse", "Europe/Paris", "FR", 43.6047, 1.4442),
        City("Bordeaux", "Europe/Paris", "FR", 44.8378, -0.5792),
        City("Strasbourg", "Europe/Paris", "FR", 48.5734, 7.7521),
        City("Lille", "Europe/Paris", "FR", 50.6292, 3.0573),
        City("Nantes", "Europe/Paris", "FR", 47.2184, -1.5536),
        City("Trehet", "Europe/Paris", "FR", 47.7306, 0.6211, aliases: ["Tréhet"]),

        // MARK: Germany
        City("Munich", "Europe/Berlin", "DE", 48.1351, 11.5820),
        City("Frankfurt", "Europe/Berlin", "DE", 50.1109, 8.6821),
        City("Hamburg", "Europe/Berlin", "DE", 53.5511, 9.9937),
        City("Cologne", "Europe/Berlin", "DE", 50.9375, 6.9603),
        City("Dusseldorf", "Europe/Berlin", "DE", 51.2277, 6.7735),
        City("Stuttgart", "Europe/Berlin", "DE", 48.7758, 9.1829),
        City("Leipzig", "Europe/Berlin", "DE", 51.3397, 12.3731),
        City("Dresden", "Europe/Berlin", "DE", 51.0504, 13.7373),
        City("Nuremberg", "Europe/Berlin", "DE", 49.4521, 11.0767),
        City("Hanover", "Europe/Berlin", "DE", 52.3759, 9.7320),

        // MARK: Italy
        City("Milan", "Europe/Rome", "IT", 45.4642, 9.1900),
        City("Naples", "Europe/Rome", "IT", 40.8518, 14.2681),
        City("Turin", "Europe/Rome", "IT", 45.0703, 7.6869),
        City("Florence", "Europe/Rome", "IT", 43.7696, 11.2558),
        City("Venice", "Europe/Rome", "IT", 45.4408, 12.3155),
        City("Bologna", "Europe/Rome", "IT", 44.4949, 11.3426),
        City("Genoa", "Europe/Rome", "IT", 44.4056, 8.9463),
        City("Palermo", "Europe/Rome", "IT", 38.1157, 13.3615),
        City("Verona", "Europe/Rome", "IT", 45.4384, 10.9916),
        City("Bari", "Europe/Rome", "IT", 41.1171, 16.8719),
        City("Messina", "Europe/Rome", "IT", 38.1938, 15.5540),
        City("Catanzaro", "Europe/Rome", "IT", 38.9098, 16.5877),
        City("Crotone", "Europe/Rome", "IT", 39.0808, 17.1271),

        // MARK: Spain & Portugal
        City("Barcelona", "Europe/Madrid", "ES", 41.3874, 2.1686),
        City("Valencia", "Europe/Madrid", "ES", 39.4699, -0.3763),
        City("Seville", "Europe/Madrid", "ES", 37.3891, -5.9845),
        City("Bilbao", "Europe/Madrid", "ES", 43.2630, -2.9350),
        City("Malaga", "Europe/Madrid", "ES", 36.7213, -4.4214),
        City("Granada", "Europe/Madrid", "ES", 37.1773, -3.5986),
        City("Porto", "Europe/Lisbon", "PT", 41.1579, -8.6291),
        City("Andorra la Vella", "Europe/Andorra", "AD", 42.5063, 1.5218),
        City("Funchal", "Atlantic/Madeira", "PT", 32.6669, -16.9241),
        City("Ponta Delgada", "Atlantic/Azores", "PT", 37.7412, -25.6756),

        // MARK: Benelux, Switzerland & Austria
        City("Rotterdam", "Europe/Amsterdam", "NL", 51.9244, 4.4777),
        City("The Hague", "Europe/Amsterdam", "NL", 52.0705, 4.3007),
        City("Utrecht", "Europe/Amsterdam", "NL", 52.0907, 5.1214),
        City("Eindhoven", "Europe/Amsterdam", "NL", 51.4416, 5.4697),
        City("Antwerp", "Europe/Brussels", "BE", 51.2194, 4.4025),
        City("Bruges", "Europe/Brussels", "BE", 51.2093, 3.2247),
        City("Geneva", "Europe/Zurich", "CH", 46.2044, 6.1432),
        City("Bern", "Europe/Zurich", "CH", 46.9480, 7.4474),
        City("Basel", "Europe/Zurich", "CH", 47.5596, 7.5886),
        City("Lausanne", "Europe/Zurich", "CH", 46.5197, 6.6323),
        City("Salzburg", "Europe/Vienna", "AT", 47.8095, 13.0550),
        City("Innsbruck", "Europe/Vienna", "AT", 47.2692, 11.4041),
        City("Graz", "Europe/Vienna", "AT", 47.0707, 15.4395),
        City("Naters", "Europe/Zurich", "CH", 46.3254, 7.9886),

        // MARK: Northern Europe
        City("Gothenburg", "Europe/Stockholm", "SE", 57.7089, 11.9746),
        City("Malmo", "Europe/Stockholm", "SE", 55.6050, 13.0038),
        City("Bergen", "Europe/Oslo", "NO", 60.3913, 5.3221),
        City("Tromso", "Europe/Oslo", "NO", 69.6492, 18.9553),
        City("Aarhus", "Europe/Copenhagen", "DK", 56.1629, 10.2039),
        City("Tampere", "Europe/Helsinki", "FI", 61.4978, 23.7610),
        City("Torshavn", "Atlantic/Faroe", "FO", 62.0107, -6.7741, aliases: ["Tórshavn"]),

        // MARK: Central & Eastern Europe
        City("Krakow", "Europe/Warsaw", "PL", 50.0647, 19.9450),
        City("Gdansk", "Europe/Warsaw", "PL", 54.3520, 18.6466),
        City("Wroclaw", "Europe/Warsaw", "PL", 51.1079, 17.0385),
        City("Brno", "Europe/Prague", "CZ", 49.1951, 16.6068),
        City("Cluj-Napoca", "Europe/Bucharest", "RO", 46.7712, 23.6236),
        City("Dubrovnik", "Europe/Zagreb", "HR", 42.6507, 18.0944),
        City("Thessaloniki", "Europe/Athens", "GR", 40.6401, 22.9444),
        City("Valletta", "Europe/Malta", "MT", 35.8989, 14.5146),
        City("Saint Petersburg", "Europe/Moscow", "RU", 59.9311, 30.3609, aliases: ["St. Petersburg", "St Petersburg"]),
        City("Kazan", "Europe/Moscow", "RU", 55.8304, 49.0661),
        City("Nizhny Novgorod", "Europe/Moscow", "RU", 56.2965, 43.9361),
        City("Sochi", "Europe/Moscow", "RU", 43.6028, 39.7342),
        City("Lviv", "Europe/Kyiv", "UA", 49.8397, 24.0297),
        City("Odesa", "Europe/Kyiv", "UA", 46.4825, 30.7233, aliases: ["Odessa"]),
        City("Kharkiv", "Europe/Kyiv", "UA", 49.9935, 36.2304),
        City("Ankara", "Europe/Istanbul", "TR", 39.9334, 32.8597),
        City("Izmir", "Europe/Istanbul", "TR", 38.4237, 27.1428),
        City("Antalya", "Europe/Istanbul", "TR", 36.8969, 30.7133),
        City("Heraklion", "Europe/Athens", "GR", 35.3387, 25.1442),
        City("Pristina", "Europe/Belgrade", "XK", 42.6629, 21.1655),
        City("Donetsk", "Europe/Kyiv", "UA", 48.0159, 37.8028),
        City("Perm", "Asia/Yekaterinburg", "RU", 58.0105, 56.2502),
        City("Yuzhno-Sakhalinsk", "Asia/Sakhalin", "RU", 46.9591, 142.7380),
        City("Petropavlovsk-Kamchatsky", "Asia/Kamchatka", "RU", 53.0245, 158.6433),

        // MARK: Middle East
        City("Abu Dhabi", "Asia/Dubai", "AE", 24.4539, 54.3773),
        City("Doha", "Asia/Qatar", "QA", 25.2854, 51.5310),
        City("Manama", "Asia/Bahrain", "BH", 26.2285, 50.5860),
        City("Kuwait City", "Asia/Kuwait", "KW", 29.3759, 47.9774),
        City("Jeddah", "Asia/Riyadh", "SA", 21.4858, 39.1925),
        City("Mecca", "Asia/Riyadh", "SA", 21.3891, 39.8579),
        City("Medina", "Asia/Riyadh", "SA", 24.5247, 39.5692),
        City("Sanaa", "Asia/Aden", "YE", 15.3694, 44.1910),
        City("Tel Aviv", "Asia/Jerusalem", "IL", 32.0853, 34.7818),
        City("Haifa", "Asia/Jerusalem", "IL", 32.7940, 34.9896),
        City("Isfahan", "Asia/Tehran", "IR", 32.6546, 51.6680),
        City("Shiraz", "Asia/Tehran", "IR", 29.5918, 52.5837),
        City("Mashhad", "Asia/Tehran", "IR", 36.2605, 59.6168),
        City("Ramallah", "Asia/Hebron", "PS", 31.9038, 35.2034),

        // MARK: South & Central Asia
        City("Mumbai", "Asia/Kolkata", "IN", 19.0760, 72.8777, aliases: ["Bombay"]),
        City("New Delhi", "Asia/Kolkata", "IN", 28.6139, 77.2090),
        City("Bengaluru", "Asia/Kolkata", "IN", 12.9716, 77.5946, aliases: ["Bangalore"]),
        City("Chennai", "Asia/Kolkata", "IN", 13.0827, 80.2707, aliases: ["Madras"]),
        City("Hyderabad", "Asia/Kolkata", "IN", 17.3850, 78.4867),
        City("Pune", "Asia/Kolkata", "IN", 18.5204, 73.8567),
        City("Ahmedabad", "Asia/Kolkata", "IN", 23.0225, 72.5714),
        City("Jaipur", "Asia/Kolkata", "IN", 26.9124, 75.7873),
        City("Kochi", "Asia/Kolkata", "IN", 9.9312, 76.2673, aliases: ["Cochin"]),
        City("Islamabad", "Asia/Karachi", "PK", 33.6844, 73.0479),
        City("Lahore", "Asia/Karachi", "PK", 31.5204, 74.3587),
        City("Chittagong", "Asia/Dhaka", "BD", 22.3569, 91.7832),
        City("Male", "Indian/Maldives", "MV", 4.1755, 73.5093),
        City("Astana", "Asia/Almaty", "KZ", 51.1694, 71.4491),

        // MARK: China
        City("Beijing", "Asia/Shanghai", "CN", 39.9042, 116.4074, aliases: ["Peking"]),
        City("Shenzhen", "Asia/Shanghai", "CN", 22.5431, 114.0579),
        City("Guangzhou", "Asia/Shanghai", "CN", 23.1291, 113.2644, aliases: ["Canton"]),
        City("Chengdu", "Asia/Shanghai", "CN", 30.5728, 104.0668),
        City("Hangzhou", "Asia/Shanghai", "CN", 30.2741, 120.1551),
        City("Wuhan", "Asia/Shanghai", "CN", 30.5928, 114.3055),
        City("Xi'an", "Asia/Shanghai", "CN", 34.3416, 108.9398, aliases: ["Xian"]),
        City("Nanjing", "Asia/Shanghai", "CN", 32.0603, 118.7969),
        City("Tianjin", "Asia/Shanghai", "CN", 39.1336, 117.2054),
        City("Suzhou", "Asia/Shanghai", "CN", 31.2989, 120.5853),
        City("Qingdao", "Asia/Shanghai", "CN", 36.0671, 120.3826),
        City("Xiamen", "Asia/Shanghai", "CN", 24.4798, 118.0894),
        City("Kunming", "Asia/Shanghai", "CN", 25.0389, 102.7183),
        City("Dalian", "Asia/Shanghai", "CN", 38.9140, 121.6147),
        City("Shenyang", "Asia/Shanghai", "CN", 41.8057, 123.4315),
        City("Changsha", "Asia/Shanghai", "CN", 28.2282, 112.9388),
        City("Zhengzhou", "Asia/Shanghai", "CN", 34.7466, 113.6253),
        City("Jinan", "Asia/Shanghai", "CN", 36.6512, 117.1201),
        City("Hefei", "Asia/Shanghai", "CN", 31.8206, 117.2272),
        City("Fuzhou", "Asia/Shanghai", "CN", 26.0745, 119.2965),
        City("Ningbo", "Asia/Shanghai", "CN", 29.8683, 121.5440),
        City("Dongguan", "Asia/Shanghai", "CN", 23.0207, 113.7518),
        City("Zhuhai", "Asia/Shanghai", "CN", 22.2710, 113.5767),
        City("Sanya", "Asia/Shanghai", "CN", 18.2528, 109.5119),
        City("Lhasa", "Asia/Shanghai", "CN", 29.6520, 91.1721),

        // MARK: Taiwan
        City("New Taipei", "Asia/Taipei", "TW", 25.0120, 121.4657),
        City("Taoyuan", "Asia/Taipei", "TW", 24.9936, 121.3010),
        City("Hsinchu", "Asia/Taipei", "TW", 24.8138, 120.9675),
        City("Taichung", "Asia/Taipei", "TW", 24.1477, 120.6736),
        City("Chiayi", "Asia/Taipei", "TW", 23.4801, 120.4491),
        City("Tainan", "Asia/Taipei", "TW", 22.9997, 120.2270),
        City("Kaohsiung", "Asia/Taipei", "TW", 22.6273, 120.3014),
        City("Keelung", "Asia/Taipei", "TW", 25.1276, 121.7392),
        City("Hualien", "Asia/Taipei", "TW", 23.9910, 121.6111),
        City("Taitung", "Asia/Taipei", "TW", 22.7583, 121.1444),

        // MARK: Japan & Korea
        City("Osaka", "Asia/Tokyo", "JP", 34.6937, 135.5023),
        City("Kyoto", "Asia/Tokyo", "JP", 35.0116, 135.7681),
        City("Yokohama", "Asia/Tokyo", "JP", 35.4437, 139.6380),
        City("Nagoya", "Asia/Tokyo", "JP", 35.1815, 136.9066),
        City("Sapporo", "Asia/Tokyo", "JP", 43.0618, 141.3545),
        City("Fukuoka", "Asia/Tokyo", "JP", 33.5904, 130.4017),
        City("Kobe", "Asia/Tokyo", "JP", 34.6901, 135.1955),
        City("Hiroshima", "Asia/Tokyo", "JP", 34.3853, 132.4553),
        City("Sendai", "Asia/Tokyo", "JP", 38.2682, 140.8694),
        City("Nara", "Asia/Tokyo", "JP", 34.6851, 135.8048),
        City("Nagasaki", "Asia/Tokyo", "JP", 32.7503, 129.8777),
        City("Naha", "Asia/Tokyo", "JP", 26.2124, 127.6809, aliases: ["Okinawa"]),
        City("Busan", "Asia/Seoul", "KR", 35.1796, 129.0756, aliases: ["Pusan"]),
        City("Incheon", "Asia/Seoul", "KR", 37.4563, 126.7052),
        City("Daegu", "Asia/Seoul", "KR", 35.8714, 128.6014),
        City("Daejeon", "Asia/Seoul", "KR", 36.3504, 127.3845),
        City("Gwangju", "Asia/Seoul", "KR", 35.1595, 126.8526),
        City("Jeju", "Asia/Seoul", "KR", 33.4996, 126.5312),

        // MARK: Southeast Asia
        City("Hanoi", "Asia/Ho_Chi_Minh", "VN", 21.0278, 105.8342),
        City("Da Nang", "Asia/Ho_Chi_Minh", "VN", 16.0544, 108.2022),
        City("Chiang Mai", "Asia/Bangkok", "TH", 18.7883, 98.9853),
        City("Phuket", "Asia/Bangkok", "TH", 7.8804, 98.3923),
        City("Penang", "Asia/Kuala_Lumpur", "MY", 5.4141, 100.3288, aliases: ["George Town"]),
        City("Johor Bahru", "Asia/Kuala_Lumpur", "MY", 1.4927, 103.7414),
        City("Kota Kinabalu", "Asia/Kuching", "MY", 5.9804, 116.0735),
        City("Bandar Seri Begawan", "Asia/Brunei", "BN", 4.9031, 114.9398),
        City("Surabaya", "Asia/Jakarta", "ID", -7.2575, 112.7521),
        City("Bandung", "Asia/Jakarta", "ID", -6.9175, 107.6191),
        City("Yogyakarta", "Asia/Jakarta", "ID", -7.7956, 110.3695),
        City("Medan", "Asia/Jakarta", "ID", 3.5952, 98.6722),
        City("Denpasar", "Asia/Makassar", "ID", -8.6705, 115.2126, aliases: ["Bali"]),
        City("Cebu", "Asia/Manila", "PH", 10.3157, 123.8854),
        City("Davao", "Asia/Manila", "PH", 7.1907, 125.4553),
        City("Mandalay", "Asia/Yangon", "MM", 21.9588, 96.0891),
        City("Naypyidaw", "Asia/Yangon", "MM", 19.7633, 96.0785),

        // MARK: Africa
        City("Cape Town", "Africa/Johannesburg", "ZA", -33.9249, 18.4241),
        City("Durban", "Africa/Johannesburg", "ZA", -29.8587, 31.0218),
        City("Pretoria", "Africa/Johannesburg", "ZA", -25.7479, 28.2293),
        City("Alexandria", "Africa/Cairo", "EG", 31.2001, 29.9187),
        City("Marrakesh", "Africa/Casablanca", "MA", 31.6295, -7.9811, aliases: ["Marrakech"]),
        City("Rabat", "Africa/Casablanca", "MA", 34.0209, -6.8416),
        City("Abuja", "Africa/Lagos", "NG", 9.0765, 7.3986),
        City("Mombasa", "Africa/Nairobi", "KE", -4.0435, 39.6682),
        City("Zanzibar", "Africa/Dar_es_Salaam", "TZ", -6.1659, 39.2026),
        City("Dodoma", "Africa/Dar_es_Salaam", "TZ", -6.1630, 35.7516),
        City("Port Louis", "Indian/Mauritius", "MU", -20.1609, 57.5012),
        City("Yamoussoukro", "Africa/Abidjan", "CI", 6.8276, -5.2893),
        City("Yaounde", "Africa/Douala", "CM", 3.8480, 11.5021, aliases: ["Yaoundé"]),
        City("Praia", "Atlantic/Cape_Verde", "CV", 14.9330, -23.5133),
        City("Jamestown", "Atlantic/St_Helena", "SH", -15.9251, -5.7179),
        City("Moroni", "Indian/Comoro", "KM", -11.7172, 43.2473),
        City("Mamoudzou", "Indian/Mayotte", "YT", -12.7806, 45.2278),
        City("Saint-Denis", "Indian/Reunion", "RE", -20.8823, 55.4504),
        City("Victoria", "Indian/Mahe", "SC", -4.6191, 55.4513),

        // MARK: Oceania
        City("Canberra", "Australia/Sydney", "AU", -35.2809, 149.1300),
        City("Gold Coast", "Australia/Brisbane", "AU", -28.0167, 153.4000),
        City("Cairns", "Australia/Brisbane", "AU", -16.9186, 145.7781),
        City("Wellington", "Pacific/Auckland", "NZ", -41.2866, 174.7756),
        City("Christchurch", "Pacific/Auckland", "NZ", -43.5321, 172.6362),
        City("Queenstown", "Pacific/Auckland", "NZ", -45.0312, 168.6626),
        City("Suva", "Pacific/Fiji", "FJ", -18.1248, 178.4501),
        City("Papeete", "Pacific/Tahiti", "PF", -17.5516, -149.5585),
        City("Honiara", "Pacific/Guadalcanal", "SB", -9.4456, 159.9729),
        City("Koror", "Pacific/Palau", "PW", 7.3419, 134.4792),
        City("Nuku'alofa", "Pacific/Tongatapu", "TO", -21.1394, -175.2018, aliases: ["Nukualofa", "Nukuʻalofa"]),
        City("Alofi", "Pacific/Niue", "NU", -19.0554, -169.9179),
        City("Mata-Utu", "Pacific/Wallis", "WF", -13.2825, -176.1736),
        City("Fale", "Pacific/Fakaofo", "TK", -9.3852, -171.2460),
        City("Taiohae", "Pacific/Marquesas", "PF", -8.9109, -140.0997),
        City("Rikitea", "Pacific/Gambier", "PF", -23.1203, -134.9692),
        City("Adamstown", "Pacific/Pitcairn", "PN", -25.0660, -130.1005),
        City("Kingston", "Pacific/Norfolk", "NF", -29.0564, 167.9596),
        City("Waitangi", "Pacific/Chatham", "NZ", -43.9500, -176.5600),

        // MARK: Remote Islands
        City("Saint-Pierre", "America/Miquelon", "PM", 46.7811, -56.1764),
        City("Grytviken", "Atlantic/South_Georgia", "GS", -54.2811, -36.5092),
        City("Diego Garcia", "Indian/Chagos", "IO", -7.3133, 72.4111),
        City("Port-aux-Francais", "Indian/Kerguelen", "TF", -49.3496, 70.2180, aliases: ["Port-aux-Français"]),
        City("Flying Fish Cove", "Indian/Christmas", "CX", -10.4217, 105.6791, aliases: ["The Settlement"]),
        City("Bantam Village", "Indian/Cocos", "CC", -12.1167, 96.8970),
    ]
}
