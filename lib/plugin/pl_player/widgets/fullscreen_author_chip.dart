import 'package:material_ui/material_ui.dart';

class FullscreenAuthorChip extends StatelessWidget {
  const FullscreenAuthorChip({
    super.key,
    required this.avatar,
    required this.name,
    required this.followed,
    required this.maxNameWidth,
    required this.onAvatarTap,
    required this.onFollow,
    this.onAvatarSecondaryTap,
  });

  final Widget avatar;
  final String name;
  final bool followed;
  final double maxNameWidth;
  final VoidCallback onAvatarTap;
  final VoidCallback? onAvatarSecondaryTap;
  final VoidCallback onFollow;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned(
            left: 0,
            right: 0,
            height: 24,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                borderRadius: const BorderRadius.all(Radius.circular(12)),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onAvatarTap,
                onSecondaryTap: onAvatarSecondaryTap,
                child: SizedBox(
                  height: 34,
                  child: Align(
                    widthFactor: 1,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        avatar,
                        if (followed) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: maxNameWidth,
                              ),
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (!followed)
                Semantics(
                  button: true,
                  label: '关注$name',
                  onTap: onFollow,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onFollow,
                    child: const SizedBox(
                      height: 34,
                      child: Align(
                        widthFactor: 1,
                        child: Padding(
                          padding: EdgeInsets.only(left: 6, right: 10),
                          child: Text(
                            '＋关注',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
