/// Человекочитаемые названия жанров Яндекс Музыки.
///
/// API отдаёт жанр альбома коротким идентификатором (`electronics`, `rusrap`),
/// а не подписью. Здесь собраны основные идентификаторы, включая поджанры,
/// которые встречаются в треках, но отсутствуют в справочнике `/genres`.
abstract final class Genres {
  static const Map<String, String> _labels = {
    // Основные жанры из справочника.
    'pop': 'Поп',
    'allrock': 'Рок',
    'rock': 'Рок',
    'indie': 'Инди',
    'metal': 'Метал',
    'alternative': 'Альтернатива',
    'dance': 'Танцевальная',
    'electronics': 'Электроника',
    'rap': 'Рэп и хип-хоп',
    'rnb': 'R&B',
    'jazz': 'Джаз',
    'blues': 'Блюз',
    'reggae': 'Регги',
    'ska': 'Ска',
    'punk': 'Панк',
    'folk': 'Музыка мира',
    'folkgenre': 'Фолк',
    'estrada': 'Эстрада',
    'shanson': 'Шансон',
    'country': 'Кантри',
    'soundtrack': 'Саундтреки',
    'relax': 'Лёгкая музыка',
    'children': 'Детская музыка',
    'forchildren': 'Детская',
    'fairytales': 'Аудиосказки',
    'poemsforchildren': 'Стихи для детей',
    'podcasts': 'Подкасты',
    'classicalmusic': 'Классика',
    'fiction': 'Художественная литература',
    'nonfictionliterature': 'Нон-фикшн',
    'booksnotinrussian': 'Аудиокниги на иностранном',
    'audiobooks': 'Разговорное',
    'islamicgenre': 'Исламская музыка',
    'naturesounds': 'Звуки природы',
    'bard': 'Авторская песня',
    'other': 'Другое',
    // Поджанры электроники и танцевальной музыки.
    'house': 'Хаус',
    'deephouse': 'Дип-хаус',
    'techhouse': 'Тех-хаус',
    'techno': 'Техно',
    'trance': 'Транс',
    'psytrance': 'Психоделический транс',
    'dubstep': 'Дабстеп',
    'drumandbass': 'Drum-and-bass',
    'bassgenre': 'Бас-музыка',
    'breakbeat': 'Брейкбит',
    'ambient': 'Эмбиент',
    'downtempo': 'Даунтемпо',
    'idm': 'IDM',
    'hardcore': 'Хардкор',
    'hardstyle': 'Хардстайл',
    'electro': 'Электро',
    'synthpop': 'Синти-поп',
    'disco': 'Диско',
    'funk': 'Фанк',
    'soul': 'Соул',
    'trap': 'Трэп',
    // Рок и метал.
    'heavymetal': 'Хеви-метал',
    'punkrock': 'Панк-рок',
    'postrock': 'Пост-рок',
    'grunge': 'Гранж',
    'emo': 'Эмо',
    'indiepop': 'Инди-поп',
    'indierock': 'Инди-рок',
    'acoustic': 'Акустика',
    'russianrock': 'Русский рок',
    'rockru': 'Русский рок',
    // Русскоязычная эстрада и рэп.
    'rusrap': 'Русский рэп',
    'ruserap': 'Русский рэп',
    'ruspop': 'Русская поп-музыка',
    'russhanson': 'Русский шансон',
    'romance': 'Романс',
    'retro': 'Ретро',
    'soviet': 'Советская эстрада',
    // Мир, латина и прочее.
    'latin': 'Латиноамериканская',
    'latina': 'Латина',
    'salsa': 'Сальса',
    'flamenco': 'Фламенко',
    'tango': 'Танго',
    'world': 'Этническая',
    'ethnic': 'Этническая',
    'kpop': 'K-pop',
    'jpop': 'J-pop',
    'anime': 'Аниме',
    'vocal': 'Вокал',
    'instrumental': 'Инструментальная',
    'piano': 'Фортепиано',
    'guitar': 'Гитара',
    'orchestra': 'Оркестр',
    'opera': 'Опера',
    'ballet': 'Балет',
    'lullaby': 'Колыбельные',
    'marching': 'Марши',
    'newage': 'Нью-эйдж',
    'gospel': 'Госпел',
  };

  /// Название жанра по идентификатору. Неизвестный идентификатор
  /// превращается в аккуратную подпись: `deep-house` → `Deep house`.
  static String label(String? slug) {
    final key = (slug ?? '').trim().toLowerCase();
    if (key.isEmpty) return 'Без жанра';
    final known = _labels[key];
    if (known != null) return known;
    final text = key.replaceAll(RegExp(r'[-_]+'), ' ').trim();
    if (text.isEmpty) return 'Без жанра';
    return text[0].toUpperCase() + text.substring(1);
  }
}
