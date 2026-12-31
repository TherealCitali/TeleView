/// Centralized selector map for Telegram's logged-out preview markup.
///
/// The `t.me/s/<username>` surface is undocumented and not a supported API:
/// classes, pagination and available fields can change without notice.
/// Keeping every selector here means a markup change is a one-file fix
/// plus a drift test (see test/preview_parser_test.dart and the markup-drift
/// smoke check in CI). Mirrors tools/tg_preview.py SELECTORS.
class PreviewSelectors {
  // Message widget (variants: tgme_widget_message, tgme_widget_message_centered, ...)
  // matched by: any element whose class contains 'tgme_widget_message' and
  // which carries a data-post attribute.
  static const String messageWidgetPrefix = 'tgme_widget_message';
  static const String dataPostAttr = 'data-post';

  // Inside a message widget
  static const String messageText = '.tgme_widget_message_text';
  static const String messageDate = '.tgme_widget_message_date';
  static const String messageDateTime = '.tgme_widget_message_date time';
  static const String messageViews = '.tgme_widget_message_views';
  static const String messagePhoto = '.tgme_widget_message_photo';
  static const String messagePhotoImg = '.tgme_widget_message_photo img';
  static const String messageVideoPlayer = 'a.tgme_widget_message_video_player';
  static const String messageVideo = 'video.tgme_widget_message_video';
  static const String messageVideoThumb = '.tgme_widget_message_video_thumb';
  static const String messageLinkPreview = 'a.tgme_widget_message_link_preview';
  static const String messageForwardFrom = '.tgme_widget_message_from_author';
  static const String messageAuthor = '.tgme_widget_message_owner_name';

  // Reactions
  static const String reaction = '.tgme_reaction';
  static const String reactionEmoji = 'tg-emoji';
  static const String reactionEmojiIdAttr = 'emoji-id';
  static const String reactionCount = '.tgme_reaction_count';
  static const String reactionPaidClass = 'tgme_reaction_paid';

  // Link preview internals
  static const String linkPreviewTitle = '.link_preview_title';
  static const String linkPreviewDescription = '.link_preview_description';
  static const String linkPreviewSiteName = '.link_preview_site_name';
  static const String linkPreviewImage = '.link_preview_image';

  // Channel metadata
  static const String channelInfo = '.tgme_channel_info';
  static const String channelTitle = '.tgme_channel_info_header_title';
  static const String channelUsername = '.tgme_channel_info_header_username';
  static const String channelDescription = '.tgme_channel_info_description';
  static const String channelCounters = '.tgme_channel_info_counters';
  static const String channelCounter = '.tgme_channel_info_counter';
  static const String channelCounterValue = '.counter_value';
  static const String channelCounterType = '.counter_type';
  static const String channelHeader = '.tgme_channel_info_header';
  static const String channelLabels = '.tgme_channel_info_header_labels';

  // Pagination
  static const String moreLink = 'a.tme_messages_more';
  static const String moreBeforeAttr = 'data-before';

  const PreviewSelectors._();
}
