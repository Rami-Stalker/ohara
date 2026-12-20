import 'package:flutter_riverpod/legacy.dart';

/// A tick raised whenever the inbox learns of new order activity — a parcel
/// placed with her shop, a status change on one of her purchases, a payment.
///
/// The screens that list orders are long-lived: the seller's queue and her
/// dashboard sit in shell branches that stay mounted while she moves between
/// tabs, so they loaded once and then showed the morning's queue all day. A
/// customer placed an order, the seller opened the app, and the order was not
/// there until she killed it. Anything that shows orders listens to this and
/// re-reads; the server stays the only thing that knows what the queue holds.
final orderActivityProvider = StateProvider<int>((ref) => 0);

/// A tick, per bottom-bar branch, raised each time its tab is tapped — whether
/// it was already selected or not.
///
/// Arriving on a tab is the moment she expects it to be current. A branch's
/// screen is kept alive by the shell, so without this it never knows she came
/// back to it.
final tabEnteredProvider = StateProvider.family<int, int>(
  (ref, branchIndex) => 0,
);
