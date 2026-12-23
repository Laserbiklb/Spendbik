import 'package:flutter/material.dart';

import 'format.dart';
import 'i18n.dart';

/// Крупная группа трат (видна на главной и в кольце статистики).
class Group {
  final String id;
  final String ru;
  final Color color;
  const Group(this.id, this.ru, this.color);

  /// Название на языке приложения.
  String get name => tr(ru);
}

/// Подкатегория. Хранится в позиции чека (Item.cat).
class Cat {
  final String id;
  final String ru;
  final String groupId;

  /// Подсказка для Gemini: какие товары сюда относятся (немецкие слова с чеков).
  final String hint;
  const Cat(this.id, this.ru, this.groupId, [this.hint = '']);

  /// Название на языке приложения.
  String get name => tr(ru);

  Group get group => groupById(groupId);
  Color get color => group.color;
}

const List<Group> kGroups = [
  Group('food', 'Продукты', Color(0xFF34D399)),
  Group('drinks', 'Напитки', Color(0xFF22D3EE)),
  Group('sweets', 'Сладкое и снеки', Color(0xFFFBBF24)),
  Group('alcohol', 'Алкоголь и табак', Color(0xFFF87171)),
  Group('eatout', 'Еда вне дома', Color(0xFFFB923C)),
  Group('home', 'Дом и быт', Color(0xFF60A5FA)),
  Group('health', 'Здоровье и уход', Color(0xFFF472B6)),
  Group('transport', 'Транспорт', Color(0xFFA78BFA)),
  Group('clothes', 'Одежда и обувь', Color(0xFFE879F9)),
  Group('fun', 'Развлечения и хобби', Color(0xFF818CF8)),
  Group('tech', 'Техника и связь', Color(0xFFA3E635)),
  Group('housing', 'Жильё и счета', Color(0xFF2DD4BF)),
  Group('other', 'Прочее', Color(0xFF94A3B8)),
];

const List<Cat> kCats = [
  // Продукты
  Cat('food_meat', 'Мясо и птица', 'food', 'raw meat, Hähnchen, Hackfleisch, Schwein, Rind, Pute, Nackensteak, Schnitzel, Gulasch, Bratwurst roh'),
  Cat('food_sausage', 'Колбаса и деликатесы', 'food', 'Wurst, Salami, Schinken, Aufschnitt, Würstchen, Wiener, Speck, Leberwurst'),
  Cat('food_fish', 'Рыба и морепродукты', 'food', 'Lachs, Thunfisch frisch, Fischstäbchen, Garnelen, Hering, Forelle'),
  Cat('food_milk', 'Молоко и сливки', 'food', 'Milch, H-Milch, Sahne, Schlagsahne, Kondensmilch'),
  Cat('food_cheese', 'Сыр', 'food', 'Käse, Gouda, Mozzarella, Feta, Frischkäse, Parmesan, Scheibenkäse'),
  Cat('food_yogurt', 'Йогурт, творог, кефир', 'food', 'Joghurt, Quark, Skyr, Kefir, Buttermilch, Schmand, Saure Sahne, Pudding'),
  Cat('food_butter', 'Масло сливочное и маргарин', 'food', 'Butter, Margarine, Kräuterbutter'),
  Cat('food_eggs', 'Яйца', 'food', 'Eier'),
  Cat('food_veg', 'Овощи', 'food', 'Kartoffeln, Zwiebeln, Knoblauch, Tomaten, Gurke, Paprika, Möhren, Kohl, Zucchini, Pilze, Champignons'),
  Cat('food_fruit', 'Фрукты и ягоды', 'food', 'Äpfel, Bananen, Orangen, Pomelo, Trauben, Beeren, Zitronen, Kiwi, Mango'),
  Cat('food_herbs', 'Зелень и салаты', 'food', 'Salat, Rucola, Petersilie, Dill, Basilikum frisch, Kräuter'),
  Cat('food_bread', 'Хлеб и булочки', 'food', 'Brot, Toast, Brötchen, Baguette, Wraps, Tortilla, Knäckebrot'),
  Cat('food_grain', 'Крупы, рис, макароны', 'food', 'Nudeln, Spaghetti, Reis, Buchweizen, Haferflocken, Couscous, Linsen, Bohnen trocken'),
  Cat('food_baking', 'Мука, сахар, для выпечки', 'food', 'Mehl, Zucker, Backpulver, Hefe, Vanillezucker, Stärke'),
  Cat('food_canned', 'Консервы и соленья', 'food', 'Dosen, Mais, Bohnen in Dose, Thunfisch Dose, Gurken im Glas, Oliven, Sauerkraut'),
  Cat('food_sauce', 'Соусы и кетчуп', 'food', 'Ketchup, Mayonnaise, Senf, Pesto, Tomatensoße, Sojasoße, Dressing, Le Gusto Saucen'),
  Cat('food_spice', 'Специи и приправы', 'food', 'Salz, Pfeffer, Gewürze, Paprikapulver, Lorbeerblätter, Brühe, Bouillon, Würzmischung'),
  Cat('food_oil', 'Растительное масло и уксус', 'food', 'Öl, Olivenöl, Sonnenblumenöl, Essig'),
  Cat('food_breakfast', 'Хлопья, мюсли, мёд, варенье', 'food', 'Müsli, Cornflakes, Honig, Marmelade, Nutella, Erdnussbutter, Aufstrich'),
  Cat('food_frozen', 'Замороженные продукты', 'food', 'TK, Tiefkühl, Pommes, Gemüse TK, Pelmeni, Frosta (but not pizza)'),
  Cat('food_pizza', 'Пицца из магазина', 'food', 'Tiefkühlpizza, Ristorante, Gustavo, Steinofen Pizza, frische Pizza aus Kühlregal'),
  Cat('food_ready', 'Готовая еда и полуфабрикаты', 'food', 'Fertiggericht, Salat Bowl, Sandwich aus Kühlregal, Instant Nudeln, Suppe Dose, Lasagne'),
  Cat('food_nuts', 'Орехи и сухофрукты', 'food', 'Nüsse, Mandeln, Cashew, Rosinen, Datteln, Trockenobst, Studentenfutter'),
  Cat('food_vegan', 'Растительные заменители', 'food', 'Tofu, Hafermilch, Sojamilch, vegane Wurst, Fleischersatz'),
  Cat('food_baby', 'Детское питание', 'food', 'Babynahrung, Brei, Hipp'),
  Cat('food_other', 'Прочие продукты', 'food'),

  // Напитки (без алкоголя)
  Cat('drk_water', 'Вода', 'drinks', 'Wasser, Mineralwasser, Sprudel, still'),
  Cat('drk_soda', 'Газировка и лимонады', 'drinks', 'Cola, Dr Pepper, Fanta, Sprite, Limo, Eistee, Mezzo Mix, Schorle'),
  Cat('drk_juice', 'Соки и смузи', 'drinks', 'Saft, Orangensaft, Apfelsaft, Nektar, Smoothie'),
  Cat('drk_energy', 'Энергетики', 'drinks', 'Red Bull, Monster, Energy Drink'),
  Cat('drk_coffee', 'Кофе домой', 'drinks', 'Kaffee Bohnen, gemahlen, Kapseln, Pads, Instantkaffee'),
  Cat('drk_tea', 'Чай и какао', 'drinks', 'Tee, Teebeutel, Kakao, Trinkschokolade'),
  Cat('drk_milkdrink', 'Молочные напитки и кофе в бутылке', 'drinks', 'Eiskaffee, Milchshake, Kakao Flasche, Latte to go Becher aus Kühlregal'),
  Cat('drk_other', 'Прочие напитки', 'drinks', 'Sirup, Sportgetränke, Isotonic'),

  // Сладкое и снеки
  Cat('sw_choc', 'Шоколад', 'sweets', 'Schokolade, Milka, Ritter Sport, Riegel, Snickers, Kinder'),
  Cat('sw_candy', 'Конфеты и мармелад', 'sweets', 'Haribo, Fruchtgummi, Bonbons, Pralinen, Lakritz'),
  Cat('sw_cookies', 'Печенье и вафли', 'sweets', 'Kekse, Waffeln, Leibniz, Oreo, Butterkeks'),
  Cat('sw_cake', 'Торты, пирожные, сладкая выпечка', 'sweets', 'Kuchen, Torte, Berliner Pfannkuchen, Donut, Muffin, Croissant süß, Plunder'),
  Cat('sw_icecream', 'Мороженое', 'sweets', 'Eis, Magnum, Eiscreme'),
  Cat('sw_chips', 'Чипсы и солёные снеки', 'sweets', 'Chips, Crunchips, Flips, Salzstangen, Cracker, Popcorn, Nachos'),
  Cat('sw_gum', 'Жвачка и леденцы', 'sweets', 'Kaugummi, Mentos, Tic Tac'),
  Cat('sw_other', 'Прочее сладкое', 'sweets', 'Müsliriegel, Proteinriegel'),

  // Алкоголь и табак
  Cat('alc_beer', 'Пиво', 'alcohol', 'Bier, Pils, Helles, Weizen, Radler, Karlskrone, Becks, Krombacher'),
  Cat('alc_nabeer', 'Безалкогольное пиво', 'alcohol', 'alkoholfrei Bier, 0,0%'),
  Cat('alc_wine', 'Вино', 'alcohol', 'Wein, Rotwein, Weißwein, Rosé, Glühwein'),
  Cat('alc_sparkling', 'Игристое', 'alcohol', 'Sekt, Prosecco, Champagner'),
  Cat('alc_spirits', 'Крепкий алкоголь', 'alcohol', 'Wodka, Whisky, Rum, Gin, Likör, Jägermeister, Korn'),
  Cat('alc_cider', 'Сидр и слабоалкогольные коктейли', 'alcohol', 'Cider, Mixgetränk, Hard Seltzer, Bacardi Breezer'),
  Cat('alc_tobacco', 'Сигареты и табак', 'alcohol', 'Zigaretten, Tabak, Drehtabak, Filter, Papers, Zigarillos'),
  Cat('alc_vape', 'Вейпы и стики', 'alcohol', 'E-Zigarette, Liquid, Einweg Vape, IQOS Heets'),
  Cat('alc_other', 'Прочее: алкоголь и табак', 'alcohol'),

  // Еда вне дома
  Cat('eat_pizza', 'Пиццерия', 'eatout', 'Pizzeria, Pizza im Restaurant oder geliefert'),
  Cat('eat_fast', 'Фастфуд и бургеры', 'eatout', "McDonald's, Burger King, KFC, Burger, Pommes im Imbiss"),
  Cat('eat_doner', 'Дёнер и шаурма', 'eatout', 'Döner, Dürüm, Falafel, Imbiss'),
  Cat('eat_asian', 'Азиатская кухня и суши', 'eatout', 'Sushi, Wok, Ramen, Thai, Vietnamesisch'),
  Cat('eat_rest', 'Рестораны', 'eatout', 'Restaurant, Hauptgericht, Bedienung, Trinkgeld'),
  Cat('eat_cafe', 'Кафе', 'eatout', 'Café, Kuchen im Café, Frühstück im Café'),
  Cat('eat_coffee', 'Кофе с собой', 'eatout', 'Coffee to go, Cappuccino, Latte, Espresso, Starbucks'),
  Cat('eat_bakery', 'Пекарня', 'eatout', 'Bäckerei, belegtes Brötchen, Brezel, Franzbrötchen, snacks from bakery counter'),
  Cat('eat_snack', 'Перекус на ходу', 'eatout', 'Hot Dog, Sandwich, Bockwurst, Currywurst, Tankstellen-Snack'),
  Cat('eat_canteen', 'Столовая и Mensa', 'eatout', 'Mensa, Kantine'),
  Cat('eat_bar', 'Бары и пабы', 'eatout', 'Bar, Kneipe, Pub, Cocktail, Bier gezapft'),
  Cat('eat_delivery', 'Доставка еды', 'eatout', 'Lieferando, Wolt, Uber Eats, Liefergebühr, Glovo, Bolt Food, Rocket'),
  Cat('eat_other', 'Прочая еда вне дома', 'eatout'),

  // Дом и быт
  Cat('home_clean', 'Чистящие средства', 'home', 'Reiniger, Allzweckreiniger, WC-Reiniger, Glasreiniger, Entkalker, Schwamm'),
  Cat('home_laundry', 'Стирка', 'home', 'Waschmittel, Weichspüler, Fleckentferner, Waschpulver'),
  Cat('home_dish', 'Средства для посуды', 'home', 'Spülmittel, Spülmaschinentabs, Klarspüler'),
  Cat('home_paper', 'Туалетная бумага и салфетки', 'home', 'Toilettenpapier, Küchenrolle, Taschentücher, Servietten'),
  Cat('home_bags', 'Пакеты, плёнка, фольга', 'home', 'Müllbeutel, Gefrierbeutel, Alufolie, Frischhaltefolie, Backpapier, Tragetasche'),
  Cat('home_kitchen', 'Посуда и кухня', 'home', 'Teller, Tasse, Pfanne, Topf, Besteck, Küchenhelfer'),
  Cat('home_textile', 'Текстиль', 'home', 'Handtuch, Bettwäsche, Decke, Kissen, Vorhang'),
  Cat('home_furniture', 'Мебель и декор', 'home', 'Möbel, IKEA, Regal, Lampe, Deko, Kerzen, Bilderrahmen'),
  Cat('home_tools', 'Инструменты и ремонт', 'home', 'Werkzeug, Schrauben, Kleber, Farbe, Baumarkt, OBI, Hornbach'),
  Cat('home_light', 'Лампочки и батарейки', 'home', 'Glühbirne, LED, Batterien, Akku'),
  Cat('home_plants', 'Растения и сад', 'home', 'Pflanzen, Blumen, Erde, Dünger, Topf'),
  Cat('home_pets', 'Товары для животных', 'home', 'Katzenfutter, Hundefutter, Katzenstreu, Tierbedarf'),
  Cat('home_other', 'Прочее для дома', 'home'),

  // Здоровье и уход
  Cat('hl_meds', 'Лекарства', 'health', 'Apotheke, Ibuprofen, Paracetamol, Medikament, Nasenspray, Rezept Zuzahlung'),
  Cat('hl_vitamins', 'Витамины и добавки', 'health', 'Vitamin, Magnesium, Nahrungsergänzung, Protein Pulver'),
  Cat('hl_firstaid', 'Аптечка', 'health', 'Pflaster, Verband, Desinfektion, Fieberthermometer'),
  Cat('hl_hygiene', 'Гигиена', 'health', 'Seife, Duschgel, Zahnpasta, Zahnbürste, Deo, Wattestäbchen'),
  Cat('hl_hair', 'Уход за волосами', 'health', 'Shampoo, Spülung, Haargel, Haarfarbe'),
  Cat('hl_skin', 'Уход за кожей', 'health', 'Creme, Bodylotion, Sonnencreme, Lippenpflege, Nivea'),
  Cat('hl_cosmetics', 'Декоративная косметика', 'health', 'Make-up, Mascara, Lippenstift, Nagellack, Parfüm'),
  Cat('hl_shave', 'Бритьё', 'health', 'Rasierer, Rasierklingen, Rasierschaum, Gillette'),
  Cat('hl_women', 'Женская гигиена', 'health', 'Binden, Tampons, Slipeinlagen'),
  Cat('hl_intim', 'Интимные товары', 'health', 'Kondome, Gleitgel'),
  Cat('hl_doctor', 'Врачи и анализы', 'health', 'Arzt, Zahnarzt, Praxisgebühr, Labor'),
  Cat('hl_optics', 'Оптика и линзы', 'health', 'Brille, Kontaktlinsen, Pflegemittel Linsen'),
  Cat('hl_barber', 'Парикмахерская', 'health', 'Friseur, Barbier, Haarschnitt'),
  Cat('hl_other', 'Прочее: здоровье и уход', 'health'),

  // Транспорт
  Cat('tr_fuel', 'Топливо', 'transport', 'Benzin, Super E10, Diesel, Tankstelle, OKKO, WOG, SOCAR, Укрнафта, А-95, ДП, газ авто'),
  Cat('tr_public', 'Общественный транспорт', 'transport', 'Bus, Bahn Ticket lokal, HVV, Deutschlandticket, Monatskarte, метро, маршрутка, проїзний, трамвай, тролейбус'),
  Cat('tr_train', 'Поезда и междугородние автобусы', 'transport', 'DB Fernverkehr, ICE, Flixbus, Flixtrain, Metronom'),
  Cat('tr_flight', 'Авиабилеты', 'transport', 'Flug, Ryanair, Lufthansa, Gepäck'),
  Cat('tr_taxi', 'Такси', 'transport', 'Taxi, Uber, Bolt, Uklon, таксі'),
  Cat('tr_rent', 'Прокат самокатов и авто', 'transport', 'E-Scooter, Lime, Tier, Car Sharing, Mietwagen'),
  Cat('tr_bike', 'Велосипед', 'transport', 'Fahrrad, Fahrradschlauch, Reparatur Fahrrad'),
  Cat('tr_parking', 'Парковка', 'transport', 'Parken, Parkhaus, Parkschein'),
  Cat('tr_car', 'Обслуживание авто', 'transport', 'Werkstatt, Öl, Scheibenwischer, Waschanlage, TÜV'),
  Cat('tr_other', 'Прочий транспорт', 'transport'),

  // Одежда и обувь
  Cat('cl_clothes', 'Одежда', 'clothes', 'T-Shirt, Hose, Jacke, Pullover, H&M, Primark, C&A'),
  Cat('cl_shoes', 'Обувь', 'clothes', 'Schuhe, Sneaker, Stiefel, Deichmann'),
  Cat('cl_under', 'Бельё и носки', 'clothes', 'Socken, Unterhose, Unterwäsche, Strumpfhose'),
  Cat('cl_sport', 'Спортивная одежда', 'clothes', 'Sportbekleidung, Laufschuhe'),
  Cat('cl_acc', 'Аксессуары и сумки', 'clothes', 'Mütze, Schal, Handschuhe, Gürtel, Tasche, Rucksack, Schmuck, Uhr'),
  Cat('cl_care', 'Ремонт и химчистка', 'clothes', 'Reinigung, Schneiderei, Schuhreparatur'),
  Cat('cl_other', 'Прочая одежда', 'clothes'),

  // Развлечения и хобби
  Cat('fun_games', 'Видеоигры', 'fun', 'Steam, PlayStation, Xbox, Nintendo, Spiel, In-Game'),
  Cat('fun_streaming', 'Стриминг и подписки', 'fun', 'Netflix, Spotify, YouTube Premium, Disney+, Prime'),
  Cat('fun_cinema', 'Кино и концерты', 'fun', 'Kino, Konzert, Theater, Ticket'),
  Cat('fun_events', 'Мероприятия, музеи, экскурсии', 'fun', 'Museum, Eintritt, Ausstellung, Freizeitpark, Escape Room'),
  Cat('fun_sport', 'Спорт и фитнес', 'fun', 'Fitnessstudio, Schwimmbad, Sportverein, Kletterhalle, Sportgeräte'),
  Cat('fun_books', 'Книги и журналы', 'fun', 'Buch, Zeitschrift, Zeitung, Thalia'),
  Cat('fun_hobby', 'Хобби и творчество', 'fun', 'Bastelbedarf, Malen, Zeichenblock, Leinwand, Modellbau'),
  Cat('fun_travel', 'Путешествия и проживание', 'fun', 'Hotel, Hostel, Airbnb, Urlaub'),
  Cat('fun_toys', 'Игрушки и настольные игры', 'fun', 'Spielzeug, Brettspiel, LEGO, Puzzle'),
  Cat('fun_other', 'Прочие развлечения', 'fun'),

  // Техника и связь
  Cat('tech_devices', 'Техника и гаджеты', 'tech', 'Handy, Laptop, Kopfhörer, Konsole, MediaMarkt, Saturn'),
  Cat('tech_acc', 'Аксессуары и кабели', 'tech', 'Kabel, Ladegerät, Hülle, USB-Stick, Maus, Tastatur'),
  Cat('tech_phone', 'Мобильная связь', 'tech', 'Handyvertrag, Prepaid Guthaben, Aufladung, Vodafone, Telekom, O2, Aldi Talk, Київстар, Kyivstar, lifecell, поповнення мобільного'),
  Cat('tech_internet', 'Интернет', 'tech', 'DSL, WLAN, Internet Vertrag, Київстар домашній, Воля, Ланет, Тріолан'),
  Cat('tech_soft', 'Программы и облачные сервисы', 'tech', 'App, Software, iCloud, Google One, ChatGPT, Claude, VPN'),
  Cat('tech_repair', 'Ремонт техники', 'tech', 'Display Reparatur, Ersatzteil'),
  Cat('tech_other', 'Прочая техника', 'tech'),

  // Жильё и счета
  Cat('hs_rent', 'Аренда', 'housing', 'Miete, Kaltmiete, Warmmiete'),
  Cat('hs_utils', 'Коммунальные услуги', 'housing', 'Nebenkosten, Heizung, Wasser, комуналка, ОСББ, опалення, водопостачання, газопостачання, Нафтогаз, вивіз сміття'),
  Cat('hs_power', 'Электричество', 'housing', 'Strom, електроенергія, ДТЕК, Yasno, обленерго'),
  Cat('hs_tv', 'ТВ-сбор', 'housing', 'Rundfunkbeitrag, GEZ'),
  Cat('hs_insurance', 'Страховки', 'housing', 'Versicherung, Haftpflicht, Krankenversicherung'),
  Cat('hs_bank', 'Банк и комиссии', 'housing', 'Kontoführungsgebühr, Gebühr, Zinsen'),
  Cat('hs_other', 'Прочие счета', 'housing'),

  // Прочее
  Cat('oth_pfand', 'Залог (Pfand)', 'other', 'Pfand, Pfandwert, Einwegpfand, Mehrwegpfand, Leergut'),
  Cat('oth_gifts', 'Подарки', 'other', 'Geschenk, Geschenkkarte, Gutschein'),
  Cat('oth_edu', 'Образование и курсы', 'other', 'Kurs, VHS, Semesterbeitrag, Lehrbuch, Prüfungsgebühr'),
  Cat('oth_office', 'Канцелярия и печать', 'other', 'Stift, Heft, Papier, Ordner, Druck, Kopie'),
  Cat('oth_post', 'Почта и посылки', 'other', 'Briefmarke, Paket, DHL, Hermes, Porto, Нова Пошта, Укрпошта, Meest'),
  Cat('oth_charity', 'Благотворительность', 'other', 'Spende, донат, ЗСУ, Повернись живим, United24, збір, банка monobank'),
  Cat('oth_fees', 'Сборы, штрафы, документы', 'other', 'Gebühr Amt, Bußgeld, Pass, Ausweis, Beglaubigung, Дія, ЦНАП, держмито, штраф, нотаріус'),
  Cat('oth_cash', 'Снятие наличных и переводы', 'other', 'Bargeld, Überweisung, зняття готівки, переказ на картку'),
  Cat('oth_other', 'Другое', 'other'),
];

/// Старые категории (до разбивки на подкатегории) → новые.
const Map<String, String> _legacyCats = {
  'food': 'food_other',
  'snacks': 'sw_other',
  'home': 'home_other',
  'health': 'hl_other',
  'transport': 'tr_other',
  'other': 'oth_other',
};

final Map<String, Cat> _catIndex = {for (final c in kCats) c.id: c};
final Map<String, Group> _groupIndex = {for (final g in kGroups) g.id: g};

Group groupById(String id) => _groupIndex[id] ?? kGroups.last;

Cat catById(String id) => _catIndex[normalizeCat(id)]!;

List<Cat> catsOf(String groupId) =>
    kCats.where((c) => c.groupId == groupId).toList();

/// Приводит любое значение к существующей подкатегории.
String normalizeCat(String id) {
  if (_catIndex.containsKey(id)) return id;
  final legacy = _legacyCats[id];
  if (legacy != null) return legacy;
  final g = _groupIndex[id];
  if (g != null) return catsOf(g.id).last.id;
  return 'oth_other';
}

bool isKnownCat(String id) => _catIndex.containsKey(id);

/// Основная валюта: в ней считается вся статистика (EUR или UAH).
/// Выбирается при первом запуске; чеки в других валютах переводятся по курсу.
String baseCur = 'EUR';

/// Символ основной валюты: €, ₴…
String get baseSym => curSymbol(baseCur);

/// Валюты, которые можно сделать основной.
const List<String> kBaseCurrencies = ['UAH', 'EUR'];

/// Примерная цена 1 евро в валюте (только для порогов и подсказок, не для расчётов).
double approxPerEur(String code) => switch (code) {
      'UAH' => 45,
      'PLN' => 4.3,
      'USD' => 1.1,
      _ => 1,
    };

/// Сумма «примерно как X евро» в основной валюте — для порогов.
double eurApprox(double eur) => eur * approxPerEur(baseCur);

/// Валюта чека.
class Currency {
  final String code;
  final String symbol;
  final String ru;
  const Currency(this.code, this.symbol, this.ru);

  String get name => tr(ru);
}

const List<Currency> kCurrencies = [
  Currency('EUR', '€', 'Евро'),
  Currency('UAH', '₴', 'Гривна'),
  Currency('PLN', 'zł', 'Злотый'),
  Currency('USD', '\$', 'Доллар'),
];

Currency currencyOf(String code) {
  for (final c in kCurrencies) {
    if (c.code == code) return c;
  }
  return kCurrencies.first;
}

String curSymbol(String code) => currencyOf(code).symbol;

String newId() => DateTime.now().microsecondsSinceEpoch.toString();

/// Исправляет год, если распознавание ошиблось (Gemini иногда читает «26» как 2025).
/// [ref] — когда чек сфотографировали. Если дата больше чем на полгода раньше
/// или в будущем, а тот же день и месяц в «правильном» году близок к [ref] —
/// берём его.
DateTime fixReceiptYear(DateTime d, DateTime ref) {
  final r = DateTime(ref.year, ref.month, ref.day);
  final diff = r.difference(d).inDays;
  if (diff <= 180 && diff >= -2) return d;
  for (final y in [r.year, r.year - 1]) {
    final c = DateTime(y, d.month, d.day);
    if (c.month != d.month) continue; // 29 февраля
    final cd = r.difference(c).inDays;
    if (cd >= -2 && cd <= 120) return c;
  }
  return d;
}

/// Когда создан объект по его id (id — микросекунды, у чеков из очереди с приставкой q-).
DateTime? idTime(String id) {
  final n = int.tryParse(id.startsWith('q-') ? id.substring(2) : id);
  if (n == null || n < 1600000000000000 || n > 4000000000000000) return null;
  return DateTime.fromMicrosecondsSinceEpoch(n);
}

class Item {
  String name;
  double qty;
  double sum; // сумма по позиции целиком (может быть отрицательной: скидка, возврат залога)
  String cat;

  /// Сколько всего кг или литров в позиции (с учётом количества), если известно от Gemini.
  double? amount;

  /// 'kg' или 'l' для [amount].
  String? amountUnit;

  Item({
    required this.name,
    this.qty = 1,
    required this.sum,
    this.cat = 'oth_other',
    this.amount,
    this.amountUnit,
  });

  Item copy() => Item(
      name: name, qty: qty, sum: sum, cat: cat, amount: amount, amountUnit: amountUnit);

  /// Вес или объём всей позиции: от Gemini, иначе из названия («500G», «2L», «6X250ML»),
  /// иначе для весового товара (дробное количество) — количество в кг.
  Measure? get measure {
    if (amount != null && amount! > 0 && (amountUnit == 'kg' || amountUnit == 'l')) {
      return Measure(amount!, amountUnit!);
    }
    final m = parseMeasure(name);
    if (m != null) return Measure(m.amount * qty, m.unit);
    if (qty > 0 && qty != qty.roundToDouble() && qty < 20) return Measure(qty, 'kg');
    return null;
  }

  /// Цена за кг или литр; null — неизвестно или это не покупка (скидка, залог).
  double? get perMeasure {
    final m = measure;
    if (m == null || m.amount <= 0 || sum <= 0 || cat == 'oth_pfand') return null;
    return sum / m.amount;
  }

  double get unit => qty > 0 ? sum / qty : sum;

  String get key => normName(name);

  Map<String, dynamic> toJson() => {
        'n': name,
        'q': qty,
        's': sum,
        'c': cat,
        if (amount != null && amountUnit != null) 'a': amount,
        if (amount != null && amountUnit != null) 'au': amountUnit,
      };

  factory Item.fromJson(Map<String, dynamic> j) {
    final cat = normalizeCat((j['c'] ?? '').toString());
    return Item(
      name: (j['n'] ?? '').toString(),
      qty: (j['q'] as num?)?.toDouble() ?? 1,
      sum: (j['s'] as num?)?.toDouble() ?? 0,
      cat: cat,
      amount: (j['a'] as num?)?.toDouble(),
      amountUnit: j['au'] as String?,
    );
  }
}

/// Вес или объём: [amount] в кг или литрах ([unit] = 'kg' | 'l').
class Measure {
  final double amount;
  final String unit;
  const Measure(this.amount, this.unit);
}

/// Вес или объём одной штуки из названия товара:
/// «500G», «1KG», «2L», «0,5 L», «330ML», «6X250ML», «6 X 0,5L», «150 g».
Measure? parseMeasure(String name) {
  final s = name.toUpperCase().replaceAll(',', '.');
  final re = RegExp(
      r'(?:(\d+)\s*[X×]\s*)?(\d+(?:\.\d+)?)\s*(KG|GR|G|ML|CL|L|КГ|Г|МЛ|Л)(?![A-ZА-ЯІЇЄ])');
  final m = re.allMatches(s).lastOrNull;
  if (m == null) return null;
  final pack = int.tryParse(m[1] ?? '') ?? 1;
  final v = double.tryParse(m[2]!) ?? 0;
  if (v <= 0 || pack <= 0 || pack > 48) return null;
  double amount;
  String unit;
  switch (m[3]) {
    case 'KG':
    case 'КГ':
      amount = v;
      unit = 'kg';
    case 'G':
    case 'GR':
    case 'Г':
      amount = v / 1000;
      unit = 'kg';
    case 'L':
    case 'Л':
      amount = v;
      unit = 'l';
    case 'CL':
      amount = v / 100;
      unit = 'l';
    default: // ML, МЛ
      amount = v / 1000;
      unit = 'l';
  }
  amount *= pack;
  // отсекаем явную ерунду: меньше 5 г/мл или больше 30 кг/л на штуку
  if (amount < 0.005 || amount > 30) return null;
  return Measure(amount, unit);
}

/// «кг» или «л» на языке приложения.
String measureUnitLabel(String unit) => unit == 'l' ? tr('л') : tr('кг');

class Receipt {
  final String id;
  String store;
  DateTime date;
  List<Item> items;
  String source; // scan | manual

  /// Валюта чека (EUR, UAH, PLN, USD). Суммы позиций хранятся в этой валюте.
  String cur;

  /// Сколько основной валюты стоит 1 единица валюты чека на дату покупки
  /// (для чека в основной валюте = 1).
  double rate;

  /// Время покупки в минутах от полуночи (null — неизвестно).
  int? minutes;

  /// Имя файла фото/PDF чека в папке receipts (null — нет).
  String? photo;

  /// Не удалять фото автоматически.
  bool keepPhoto;

  /// Распознан в фоне из очереди — пользователь ещё не проверил.
  bool review;

  /// Итог, напечатанный на чеке (для проверки суммы позиций).
  double? declared;

  /// Курс примерный (не было интернета) — уточнится сам, когда появится сеть.
  bool rateApprox;

  /// Дату проверил человек (сохранил чек в редакторе) — автоматическая
  /// починка года её больше не трогает.
  bool yearChecked;

  Receipt({
    required this.id,
    required this.store,
    required this.date,
    required this.items,
    this.source = 'scan',
    String? cur,
    this.rate = 1,
    this.minutes,
    this.photo,
    this.keepPhoto = false,
    this.review = false,
    this.declared,
    this.rateApprox = false,
    this.yearChecked = false,
  }) : cur = cur ?? baseCur;

  bool get isBase => cur == baseCur;

  /// Итог в основной валюте — для статистики.
  double get totalBase => total * rate;

  double get total {
    var t = 0.0;
    for (final i in items) {
      t += i.sum;
    }
    return t;
  }

  Receipt copy() => Receipt(
        id: id,
        store: store,
        date: date,
        items: items.map((e) => e.copy()).toList(),
        source: source,
        cur: cur,
        rate: rate,
        minutes: minutes,
        photo: photo,
        keepPhoto: keepPhoto,
        review: review,
        declared: declared,
        rateApprox: rateApprox,
        yearChecked: yearChecked,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'st': store,
        'd': dateKey(date),
        'src': source,
        if (cur != 'EUR') 'cur': cur,
        if (rate != 1) 'rate': rate,
        if (minutes != null) 't': timeStr(minutes!),
        if (photo != null) 'ph': photo,
        if (keepPhoto) 'kp': true,
        if (review) 'rv': true,
        if (declared != null) 'dt': declared,
        if (rateApprox) 'ra': true,
        if (yearChecked) 'yf': true,
        'it': items.map((e) => e.toJson()).toList(),
      };

  static Receipt? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final j = Map<String, dynamic>.from(raw);
    final d = parseDateKey((j['d'] ?? '').toString());
    if (d == null) return null;
    final list = <Item>[];
    final rawItems = j['it'];
    if (rawItems is List) {
      for (final e in rawItems) {
        if (e is Map) list.add(Item.fromJson(Map<String, dynamic>.from(e)));
      }
    }
    return Receipt(
      id: (j['id'] ?? newId()).toString(),
      store: (j['st'] ?? '').toString(),
      date: d,
      items: list,
      source: (j['src'] ?? 'scan').toString(),
      cur: currencyOf((j['cur'] ?? 'EUR').toString()).code,
      rate: (j['rate'] as num?)?.toDouble() ?? 1,
      minutes: parseTime((j['t'] ?? '').toString()),
      photo: j['ph'] is String ? j['ph'] as String : null,
      keepPhoto: j['kp'] == true,
      review: j['rv'] == true,
      rateApprox: j['ra'] == true,
      yearChecked: j['yf'] == true,
      declared: (j['dt'] as num?)?.toDouble(),
    );
  }
}


/// Регулярная трата (аренда, подписки): добавляется сама каждый месяц.
class Recurring {
  final String id;
  String name;
  double sum; // в основной валюте
  String cat;
  int day; // день месяца 1–31 (в коротких месяцах — последний день)

  /// Первый месяц, за который трату нужно добавлять.
  DateTime start;

  /// Последний месяц, за который трата уже добавлена (null — ещё ни разу).
  DateTime? last;

  Recurring({
    required this.id,
    required this.name,
    required this.sum,
    required this.cat,
    required this.day,
    required this.start,
    this.last,
  });

  /// Id чека, созданного этой тратой за месяц — защищает от дублей.
  String receiptId(DateTime month) =>
      'rec-$id-${month.year}-${two(month.month)}';

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        's': sum,
        'c': cat,
        'day': day,
        'start': dateKey(start),
        if (last != null) 'last': dateKey(last!),
      };

  static Recurring? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final j = Map<String, dynamic>.from(raw);
    final start = parseDateKey((j['start'] ?? '').toString());
    if (start == null) return null;
    final l = parseDateKey((j['last'] ?? '').toString());
    return Recurring(
      id: (j['id'] ?? newId()).toString(),
      name: (j['n'] ?? '').toString(),
      sum: (j['s'] as num?)?.toDouble() ?? 0,
      cat: normalizeCat((j['c'] ?? '').toString()),
      day: _clampDay((j['day'] as num?)?.toInt() ?? 1),
      start: DateTime(start.year, start.month),
      last: l == null ? null : DateTime(l.year, l.month),
    );
  }
}

int _clampDay(int d) => d < 1 ? 1 : (d > 31 ? 31 : d);
