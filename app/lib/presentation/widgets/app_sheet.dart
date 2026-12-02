import 'package:flutter/material.dart';
import '../../core/theme/app_space.dart';
import '../../core/theme/app_typography.dart';

/// Единый заголовок нижней шторки (ручка 32×4 как в теме, заголовок, подзаголовок и доп. действие).
class AppSheetHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool showHandle;
  final bool showClose;
  final VoidCallback? onClose;
  final bool fullWidthTitle;
  final bool compactTitle;
  final EdgeInsetsGeometry? padding;

  const AppSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showHandle = true,
    this.showClose = true,
    this.onClose,
    this.fullWidthTitle = false,
    this.compactTitle = false,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final titleWidget = Semantics(
      header: true,
      child: Text(title,
          style: compactTitle
              ? AppTypography.bodySm
                  .copyWith(color: p.ink, fontWeight: FontWeight.w700)
              : AppTypography.title.copyWith(color: p.ink),
          maxLines: fullWidthTitle ? null : 2,
          overflow: fullWidthTitle ? null : TextOverflow.ellipsis),
    );
    return Padding(
      padding: padding ??
          const EdgeInsets.fromLTRB(
            Space.x4,
            Space.x2,
            Space.x4,
            Space.x3,
          ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHandle) ...[
            Center(
              child: Container(
                width: Space.x8,
                height: Space.x1,
                decoration: BoxDecoration(
                  color: p.sheetHandle,
                  borderRadius: Radii.chipAll,
                ),
              ),
            ),
            const SizedBox(height: Space.x3),
          ],
          if (fullWidthTitle) titleWidget,
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (fullWidthTitle)
                const Spacer()
              else
                Expanded(child: titleWidget),
              if (trailing != null) ...[
                const SizedBox(width: Space.x2),
                trailing!,
              ],
              if (showClose && (onClose != null || Navigator.canPop(context))) ...[
                const SizedBox(width: Space.x1),
                IconButton(
                  onPressed: onClose ?? () => Navigator.maybePop(context),
                  tooltip: 'Закрыть',
                  icon: Icon(
                    Icons.close_rounded,
                    size: IconSizes.lg,
                    color: p.inkSecondary,
                  ),
                ),
              ],
            ],
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: Space.x1),
            Text(
              subtitle!,
              style: AppTypography.bodySm.copyWith(color: p.inkSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

/// Единый каркас нижней шторки: ограничитель ширины (640 dp), заголовок,
/// прокручиваемая область, уведомление поверх шторки и закреплённый низ (`SafeArea`).
class AppSheetScaffold extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? headerExtra;
  final Widget child;
  final Widget? footer;
  final double maxHeightFactor;
  final bool scrollable;
  final bool showHandle;
  final bool showClose;
  final VoidCallback? onClose;
  final bool fullWidthTitle;
  final bool compactTitle;
  final String? noticeText;
  final bool noticeIsError;
  final EdgeInsetsGeometry? bodyPadding;
  final bool pinFooter;
  final bool softBottomEdge;

  const AppSheetScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.headerExtra,
    required this.child,
    this.footer,
    this.maxHeightFactor = 0.9,
    this.scrollable = true,
    this.showHandle = true,
    this.showClose = true,
    this.onClose,
    this.fullWidthTitle = false,
    this.compactTitle = false,
    this.noticeText,
    this.noticeIsError = false,
    this.bodyPadding,
    this.pinFooter = false,
    this.softBottomEdge = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final mq = MediaQuery.of(context);
    final textScale = mq.textScaler.scale(1.0);
    final basePadding = bodyPadding ??
        const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x4);
    final resolvedPadding = footer == null && mq.viewInsets.bottom > 0
        ? basePadding.add(EdgeInsets.only(bottom: mq.viewInsets.bottom))
        : basePadding;
    final maxH = mq.size.height * maxHeightFactor;
    final scrollEntireSheet = AppLayout.isTightSheet(mq.size.height, textScale);

    final headerWidget = AppSheetHeader(
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      showHandle: showHandle,
      showClose: showClose,
      onClose: onClose,
      fullWidthTitle: fullWidthTitle,
      compactTitle: compactTitle,
    );

    final noticeWidget = noticeText != null && noticeText!.isNotEmpty
        ? Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.x4,
                Space.x2,
                Space.x4,
                0,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.x3,
                  vertical: Space.x2,
                ),
                decoration: BoxDecoration(
                  color: noticeIsError ? p.dangerSoft : p.accentSoft,
                  borderRadius: Radii.fieldAll,
                ),
                child: Row(
                  children: [
                    Icon(
                      noticeIsError
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_outline_rounded,
                      size: IconSizes.btn,
                      color: noticeIsError ? p.danger : p.accent,
                    ),
                    const SizedBox(width: Space.x2),
                    Expanded(
                      child: Text(
                        noticeText!,
                        style: AppTypography.bodySm.copyWith(
                          color: noticeIsError ? p.danger : p.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        : null;

    final footerWidget = footer != null
        ? Container(
            decoration: BoxDecoration(
              color: p.surface,
              border: Border(
                top: BorderSide(color: p.divider, width: 1),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              Space.x4,
              Space.x3,
              Space.x4,
              Space.x4 + mq.viewInsets.bottom,
            ),
            child: footer!,
          )
        : null;

    Widget scrollEdge(Widget viewport) {
      if (!softBottomEdge) return viewport;
      return Stack(
        fit: StackFit.passthrough,
        children: [
          viewport,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: Space.x6,
            child: IgnorePointer(
              child: DecoratedBox(
                  decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [p.surface.withOpacity(0), p.surface, p.surface],
                  stops: const [0, .44, 1],
                ),
              )),
            ),
          ),
        ],
      );
    }

    final tightViewport = scrollEntireSheet
        ? scrollEdge(SingleChildScrollView(
            padding: EdgeInsets.only(
                bottom: footer == null ? mq.viewInsets.bottom : 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                headerWidget,
                if (headerExtra != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                        Space.x4, 0, Space.x4, Space.x3),
                    child: headerExtra!,
                  ),
                Divider(height: 1, thickness: 1, color: p.divider),
                Padding(padding: basePadding, child: child),
                if (noticeWidget != null) noticeWidget,
                if (!pinFooter && footerWidget != null) footerWidget,
              ],
            ),
          ))
        : null;

    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: Space.maxWidth,
          maxHeight: maxH,
          minHeight: pinFooter && footer != null ? maxH : 0,
        ),
        child: Material(
          color: p.surface,
          borderRadius: Radii.sheetTop,
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: tightViewport != null
                ? (pinFooter && footerWidget != null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: tightViewport),
                          footerWidget
                        ],
                      )
                    : tightViewport)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      headerWidget,
                      if (headerExtra != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            Space.x4,
                            0,
                            Space.x4,
                            Space.x3,
                          ),
                          child: headerExtra!,
                        ),
                      Divider(height: 1, thickness: 1, color: p.divider),
                      Flexible(
                        fit: pinFooter && footer != null
                            ? FlexFit.tight
                            : FlexFit.loose,
                        child: scrollable
                            ? scrollEdge(SingleChildScrollView(
                                padding: resolvedPadding,
                                child: child,
                              ))
                            : Padding(
                                padding: resolvedPadding,
                                child: child,
                              ),
                      ),
                      if (noticeWidget != null) noticeWidget,
                      if (footerWidget != null) footerWidget,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
