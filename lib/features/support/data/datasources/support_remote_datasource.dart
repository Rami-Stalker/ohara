import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/features/support/data/models/support_models.dart';
import 'package:ohara/features/support/domain/entities/support_ticket.dart';

abstract interface class SupportRemoteDataSource {
  /// Her conversations, the most recently active first.
  Future<List<SupportTicket>> tickets();

  Future<SupportTicketDetail> ticket(String id);

  /// Opens a conversation. The server folds a second identical one into the
  /// open first, so a double tap cannot start two.
  Future<SupportTicketDetail> open(SupportTicketDraft draft);

  Future<SupportMessage> reply(String id, String body);

  Future<void> close(String id);
}

final class SupportRemoteDataSourceImpl extends BaseRemoteDataSource
    implements SupportRemoteDataSource {
  const SupportRemoteDataSourceImpl(super.dio);

  @override
  Future<List<SupportTicket>> tickets() async =>
      supportTicketsFromJson(await getList(ApiEndpoints.supportTickets));

  @override
  Future<SupportTicketDetail> ticket(String id) async =>
      supportTicketDetailFromJson(
        await getJson(ApiEndpoints.supportTicket(id)),
      );

  @override
  Future<SupportTicketDetail> open(SupportTicketDraft draft) async =>
      supportTicketDetailFromJson(
        await postJson(
          ApiEndpoints.supportTickets,
          body: supportTicketDraftToJson(draft),
        ),
      );

  @override
  Future<SupportMessage> reply(String id, String body) async =>
      supportMessageFromJson(
        await postJson(
          ApiEndpoints.supportTicketMessages(id),
          body: {'body': body.trim()},
        ),
      );

  @override
  Future<void> close(String id) async {
    await postJson(ApiEndpoints.supportTicketClose(id));
  }
}
