/// A reply worth offering under the last message — what she would most
/// likely say next. The words are the screen's to choose (they are
/// translated); this only decides which ones fit.
enum SmartReply {
  // The shop side, answering a customer.
  sellerGreeting,
  sellerAvailableYes,
  sellerAvailableCheck,
  sellerAvailableNo,
  sellerSizeAsk,
  sellerSizeChart,
  sellerDeliveryWhere,
  sellerDeliveryDetails,
  sellerPriceOnPage,
  sellerPriceOffer,
  sellerOrderCheck,
  sellerWelcome,
  sellerOnIt,

  // The customer, answering a shop.
  buyerYes,
  buyerNo,
  buyerThanks,
  buyerOk,
  buyerWantIt,
  buyerHowMuch,
  buyerGreeting,
}

/// «ردود مقترحة» — Gmail-style suggestions under the last message.
///
/// Deliberately simple and local: a handful of intents recognised from the
/// words a customer or a boutique actually writes here (Levantine, Gulf and
/// standard Arabic, and English), so it is instant, works offline, and sends
/// nothing anywhere. It never invents a fact — no price, no date, no stock
/// count — because a wrong fact in a shop's mouth is worse than no
/// suggestion. And it never sends: a tap puts the words in the field, where
/// she can change them.
abstract final class SmartReplyEngine {
  /// At most this many chips; more is a menu, not a suggestion.
  static const maxSuggestions = 3;

  /// Suggestions for answering [incoming], the other side's latest message.
  /// [asSeller] is true when she is the shop answering a customer.
  static List<SmartReply> suggest(String incoming, {required bool asSeller}) {
    final text = normalize(incoming);
    if (text.trim().isEmpty) return const [];
    final tokens = _tokens(text);
    bool has(List<String> stems) => _matches(tokens, stems);

    // One group per thing she asked about, best answer first.
    final groups = <List<SmartReply>>[];
    void add(List<SmartReply> group) => groups.add(group);
    bool none() => groups.isEmpty;

    // A greeting opens a message: «صباح الخير» is one, «غداً صباحاً» is not.
    final greeting = _matches(tokens.take(2).toList(), _greeting);
    final thanks = has(_thanks);
    final isQuestion = incoming.contains('?') || incoming.contains('؟');

    if (asSeller) {
      if (has(_availability)) {
        add(const [
          SmartReply.sellerAvailableYes,
          SmartReply.sellerAvailableCheck,
          SmartReply.sellerAvailableNo,
        ]);
      }
      if (has(_size)) {
        add(const [SmartReply.sellerSizeAsk, SmartReply.sellerSizeChart]);
      }
      if (has(_delivery)) {
        add(const [
          SmartReply.sellerDeliveryWhere,
          SmartReply.sellerDeliveryDetails,
        ]);
      }
      if (has(_price)) {
        add(const [SmartReply.sellerPriceOnPage, SmartReply.sellerPriceOffer]);
      }
      if (has(_order)) add(const [SmartReply.sellerOrderCheck]);
      if (thanks) add(const [SmartReply.sellerWelcome]);
      if (greeting && none()) add(const [SmartReply.sellerGreeting]);
      // A question nothing above recognised still deserves an answer soon.
      if (none() && isQuestion) add(const [SmartReply.sellerOnIt]);
    } else {
      if (has(_price) || has(_availability)) {
        add(const [SmartReply.buyerWantIt]);
      }
      if (isQuestion) add(const [SmartReply.buyerYes, SmartReply.buyerNo]);
      if (thanks) add(const [SmartReply.buyerThanks]);
      if (greeting && none()) add(const [SmartReply.buyerGreeting]);
      if (none()) {
        add(const [SmartReply.buyerOk, SmartReply.buyerThanks]);
      }
      if (!isQuestion && has(_product) && !has(_price)) {
        add(const [SmartReply.buyerHowMuch]);
      }
    }
    // Round-robin across the groups, so a message asking about stock *and*
    // size offers an answer to each, rather than three about stock.
    final replies = <SmartReply>[];
    for (var rank = 0; replies.length < maxSuggestions; rank++) {
      var any = false;
      for (final group in groups) {
        if (rank >= group.length) continue;
        any = true;
        final reply = group[rank];
        if (!replies.contains(reply)) replies.add(reply);
        if (replies.length == maxSuggestions) break;
      }
      if (!any) break;
    }
    return List.unmodifiable(replies);
  }

  /// Lower-case, no diacritics or tatweel, and the letters people use
  /// interchangeably folded together (أ إ آ → ا, ى → ي, ة → ه).
  static String normalize(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp('[ً-ْٰـ]'), '')
        .replaceAll(RegExp('[أإآ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه');
  }

  static List<String> _tokens(String text) =>
      text.split(RegExp(r'[^a-zء-ي0-9]+')).where((t) => t.isNotEmpty).toList();

  /// A stem marked `=` must be the whole word, allowing only «و»/«ف» before
  /// it («وكم») — short words like «كم» would otherwise match inside «لكم»
  /// ("to you"). Any other stem matches the start of a word, after the
  /// prefixes Arabic attaches: one letter (و ب ل ف ك), the article «ال», or
  /// both («بالمقاس»).
  static bool _matches(List<String> tokens, List<String> stems) {
    for (final raw in stems) {
      final exact = raw.startsWith('=');
      final stem = normalize(exact ? raw.substring(1) : raw);
      for (final token in tokens) {
        if (exact) {
          final bare = token.length > stem.length && 'وف'.contains(token[0])
              ? token.substring(1)
              : token;
          if (token == stem || bare == stem) return true;
          continue;
        }
        for (final form in _forms(token)) {
          if (form.startsWith(stem)) return true;
        }
      }
    }
    return false;
  }

  /// [token] with the prefixes Arabic attaches peeled off, one way at a time.
  static Iterable<String> _forms(String token) sync* {
    yield token;
    var rest = token;
    if (rest.length > 2 && 'وبلفك'.contains(rest[0])) {
      rest = rest.substring(1);
      yield rest;
    }
    if (rest.length > 3 && rest.startsWith('ال')) yield rest.substring(2);
    if (token.length > 3 && token.startsWith('ال')) yield token.substring(2);
  }

  static const _greeting = [
    'مرحب',
    'السلام',
    'سلام',
    '=هلا',
    'اهلين',
    '=اهلا',
    'صباح',
    'مسا',
    '=hi',
    'hello',
    '=hey',
  ];
  static const _thanks = [
    'شكر',
    'يسلم',
    'مشكور',
    'تسلم',
    'ممنون',
    'thank',
    '=thx',
  ];
  static const _availability = [
    'متوفر',
    'متوافر',
    'موجود',
    'بعده',
    'لسه',
    'لسا',
    'خلص',
    'نفد',
    'available',
    'stock',
  ];
  static const _size = ['مقاس', 'قياس', 'نمره', 'سايز', 'size', 'طول', 'وزن'];
  static const _delivery = [
    'توصيل',
    'شحن',
    'يوصل',
    'توصل',
    'بتوصل',
    'delivery',
    'shipping',
  ];
  static const _price = [
    'سعر',
    'اسعار',
    '=كم',
    '=بكم',
    'قديش',
    'قداش',
    'ثمن',
    'خصم',
    'عرض',
    'تخفيض',
    'price',
    'cost',
    'discount',
  ];
  static const _order = ['طلب', 'طلبي', 'اوردر', 'order', 'شحنتي', 'وين'];
  static const _product = ['قطعه', 'فستان', 'موديل', 'لون', 'الوان'];
}
