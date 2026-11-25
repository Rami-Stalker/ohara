import 'package:ohara/features/chat/domain/services/smart_reply_engine.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// The words for each [SmartReply], in her language.
extension SmartReplyLabel on SmartReply {
  String label(AppLocalizations l10n) => switch (this) {
    SmartReply.sellerGreeting => l10n.chatSmartReplySellerGreeting,
    SmartReply.sellerAvailableYes => l10n.chatSmartReplySellerAvailableYes,
    SmartReply.sellerAvailableCheck => l10n.chatSmartReplySellerAvailableCheck,
    SmartReply.sellerAvailableNo => l10n.chatSmartReplySellerAvailableNo,
    SmartReply.sellerSizeAsk => l10n.chatSmartReplySellerSizeAsk,
    SmartReply.sellerSizeChart => l10n.chatSmartReplySellerSizeChart,
    SmartReply.sellerDeliveryWhere => l10n.chatSmartReplySellerDeliveryWhere,
    SmartReply.sellerDeliveryDetails =>
      l10n.chatSmartReplySellerDeliveryDetails,
    SmartReply.sellerPriceOnPage => l10n.chatSmartReplySellerPriceOnPage,
    SmartReply.sellerPriceOffer => l10n.chatSmartReplySellerPriceOffer,
    SmartReply.sellerOrderCheck => l10n.chatSmartReplySellerOrderCheck,
    SmartReply.sellerWelcome => l10n.chatSmartReplySellerWelcome,
    SmartReply.sellerOnIt => l10n.chatSmartReplySellerOnIt,
    SmartReply.buyerYes => l10n.chatSmartReplyBuyerYes,
    SmartReply.buyerNo => l10n.chatSmartReplyBuyerNo,
    SmartReply.buyerThanks => l10n.chatSmartReplyBuyerThanks,
    SmartReply.buyerOk => l10n.chatSmartReplyBuyerOk,
    SmartReply.buyerWantIt => l10n.chatSmartReplyBuyerWantIt,
    SmartReply.buyerHowMuch => l10n.chatSmartReplyBuyerHowMuch,
    SmartReply.buyerGreeting => l10n.chatSmartReplyBuyerGreeting,
  };
}
