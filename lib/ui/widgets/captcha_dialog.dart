import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../data/models.dart';
import '../routes.dart';
import 'common.dart';

/// 弹出风控验证码校验框，返回用户输入的验证码文本；取消或转交网页验证则返回 `null`。
Future<String?> showCaptchaDialog(
  BuildContext context, {
  required TiebaCaptchaChallenge challenge,
}) {
  return showFloatingDialog<String>(
    context: context,
    child: _CaptchaDialog(challenge: challenge),
  );
}

class _CaptchaDialog extends StatefulWidget {
  const _CaptchaDialog({required this.challenge});

  final TiebaCaptchaChallenge challenge;

  @override
  State<_CaptchaDialog> createState() => _CaptchaDialogState();
}

class _CaptchaDialogState extends State<_CaptchaDialog> {
  final TextEditingController _ctrl = TextEditingController();
  int _refreshNonce = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String _bustedUrl(String raw) {
    if (raw.isEmpty) return '';
    final sep = raw.contains('?') ? '&' : '?';
    return _refreshNonce == 0 ? raw : '$raw${sep}t=$_refreshNonce';
  }

  void _submit() {
    final code = _ctrl.text.trim();
    if (code.isEmpty) return;
    Navigator.of(context).pop(code);
  }

  Future<void> _openWebFallback() async {
    final url = widget.challenge.displayUrl.isNotEmpty
        ? widget.challenge.displayUrl
        : widget.challenge.slideEndpoint;
    if (url.isEmpty) return;
    Navigator.of(context).pop();
    await openWeb(context, url, title: '安全验证');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final c = widget.challenge;
    final imgUrl = _bustedUrl(c.vcodePicUrl);
    final hasWebFallback =
        c.isSliderCaptcha ||
        c.endpoint.isNotEmpty ||
        c.slideEndpoint.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '需要安全验证',
            style: AppTextStyle.title3.of(context),
          ),
          if (c.message.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              c.message,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          if (!c.isSliderCaptcha && imgUrl.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(context.corner(AppCorner.sm)),
              child: Container(
                height: 68,
                color: context.surfaceLevel.next.colorOf(scheme),
                alignment: Alignment.center,
                child: Image.network(
                  imgUrl,
                  height: 64,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Text(
                    '验证码图片加载失败，可点击刷新',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FrostedTapSurface(
                onPressed: () => setState(() => _refreshNonce++),
                radius: context.corner(AppCorner.sm),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Text(
                    '看不清？刷新',
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.primary),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _ctrl,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                hintText: '输入图中的验证码',
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.surfaceLevel.next.colorOf(scheme),
                borderRadius: BorderRadius.circular(
                  context.corner(AppCorner.sm),
                ),
              ),
              child: Text(
                '当前触发了滑动或网页人机验证，你的草稿已保留。请完成网页验证后返回重试提交。',
                style: AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (hasWebFallback)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: OutlinedButton(
                    onPressed: _openWebFallback,
                    child: const Text('网页验证'),
                  ),
                ),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              if (!c.isSliderCaptcha && imgUrl.isNotEmpty) ...[
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _submit,
                  child: const Text('提交'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
