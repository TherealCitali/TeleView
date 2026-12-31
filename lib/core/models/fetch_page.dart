import 'channel.dart';
import 'message.dart';

/// One page of a channel feed, in canonical model form.
///
/// [nextBefore] is the `?before=` value for the next (older) page. It is
/// the smallest message id on this page — Telegram's preview is the source
/// of truth (the page's own older-posts link), with this as a fallback.
/// Message ids have gaps from deleted posts, so never compute it by
/// subtracting a fixed offset.
class FetchPage {
  final Channel channel;
  final List<Message> messages;
  final int? nextBefore;
  final bool hasMore;

  const FetchPage({
    required this.channel,
    required this.messages,
    this.nextBefore,
    this.hasMore = false,
  });

  factory FetchPage.fromJson(Map<String, dynamic> j) => FetchPage(
        channel: Channel.fromJson(j['channel'] as Map<String, dynamic>),
        messages: (j['messages'] as List)
            .map((e) => Message.fromJson(e as Map<String, dynamic>))
            .toList(),
        nextBefore: (j['nextBefore'] as num?)?.toInt(),
        hasMore: j['hasMore'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'channel': channel.toJson(),
        'messages': messages.map((m) => m.toJson()).toList(),
        'nextBefore': nextBefore,
        'hasMore': hasMore,
      };
}
