import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../utils/reduced_motion.dart';
import '../../utils/url_utils.dart';

const _titles = {
  'mag', 'dr', 'di', 'dipl', 'bsc', 'msc', 'ba', 'ma', 'prof', //
};

bool _isTitle(String word) =>
    word.endsWith('.') || _titles.contains(word.toLowerCase());

/// „JB" for „Julia Berger": the first letters of the first and the last
/// word; „?" for a blank name.
String nameInitials(String name) {
  final all = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (all.isEmpty) return '?';
  // Leading titles („Mag.", „Dr", „DI") are no initials; a name of titles
  // alone keeps them.
  final named = all.skipWhile(_isTitle);
  final words = named.isEmpty ? all : named;
  String first(String w) => String.fromCharCode(w.runes.first).toUpperCase();
  if (words.length == 1) return first(words.first);
  return first(words.first) + first(words.last);
}

/// A practice's logo in a rounded square: the image (shimmer while it
/// loads) or, without one or when it fails, the initials of [name].
/// Decorative: the name is always written beside it.
class PracticeLogo extends StatelessWidget {
  const PracticeLogo({
    super.key,
    required this.name,
    this.url,
    this.size = AppConstants.iconBadgeMd,
    this.radius = AppConstants.radiusMd,
    this.fontSize = AppTheme.fontSizeBody,
  });

  static const placeholderKey = Key('practice_logo_placeholder');

  final String name;
  final String? url;
  final double size;

  /// The tile's corner radius ([AppConstants.radiusFull]: a circle).
  final double radius;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: AppTheme.primarySoft,
      child: Text(
        nameInitials(name),
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          color: AppTheme.foreground,
        ),
      ),
    );
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: url == null || !isHttpUrl(url)
            ? fallback
            : ColoredBox(
                color: AppTheme.background,
                child: CachedNetworkImage(
                  imageUrl: url,
                  width: size,
                  height: size,
                  fit: BoxFit.contain,
                  memCacheHeight: (size * dpr).round(),
                  maxHeightDiskCache: (size * dpr).round(),
                  placeholder: (context, _) => ReducedMotion.shimmer(
                    context,
                    baseColor: AppTheme.muted,
                    highlightColor: AppTheme.background,
                    child: Container(
                      key: placeholderKey,
                      width: size,
                      height: size,
                      color: AppTheme.muted,
                    ),
                  ),
                  errorWidget: (_, _, _) => fallback,
                ),
              ),
      ),
    );
  }
}
