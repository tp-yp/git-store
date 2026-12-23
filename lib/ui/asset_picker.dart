import 'package:material_ui/material_ui.dart';

import '../core/asset_matcher.dart';
import '../core/models.dart';
import '../platform/device.dart';
import 'strings.dart';
import 'widgets.dart';

/// The files of a release, best fit for this device first. Files for other
/// systems stay behind "show all" so the usual choice is short.
class AssetPicker extends StatefulWidget {
  const AssetPicker({super.key, required this.assets, required this.selected, required this.onSelect});

  final List<ReleaseAsset> assets;
  final String? selected;
  final ValueChanged<ReleaseAsset> onSelect;

  @override
  State<AssetPicker> createState() => _AssetPickerState();
}

class _AssetPickerState extends State<AssetPicker> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = Theme.of(context).colorScheme;
    final sorted = sortForDevice(widget.assets, deviceOs, deviceArch);
    if (sorted.isEmpty) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text(s.noAssets));
    }
    int fit(ReleaseAsset a) => suitability(a.name, deviceOs, deviceArch);
    final fitting = sorted.where((a) => fit(a) > 0 || a.name == widget.selected).toList();
    final shown = _all || fitting.isEmpty ? sorted : fitting;
    final best = fit(sorted.first) > 0 ? sorted.first.name : null;
    return RadioGroup<String>(
      groupValue: widget.selected,
      onChanged: (name) => widget.onSelect(widget.assets.firstWhere((a) => a.name == name)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final a in shown)
            RadioListTile<String>(
              value: a.name,
              contentPadding: EdgeInsets.zero,
              title: Ltr(a.name, maxLines: 2, style: const TextStyle(fontSize: 14.5)),
              subtitle: Text(
                a.name == best ? '${formatSize(a.size)}  ·  ${s.recommended}' : formatSize(a.size),
                style: TextStyle(fontSize: 12.5, color: a.name == best ? c.primary : c.onSurfaceVariant),
              ),
            ),
          if (shown.length < sorted.length)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(onPressed: () => setState(() => _all = true), child: Text(s.showAll(sorted.length))),
            ),
        ],
      ),
    );
  }
}

Future<ReleaseAsset?> pickAsset(BuildContext context, TrackedRepo repo, String? selected) {
  var choice = repo.latest!.assets.where((a) => a.name == selected).firstOrNull;
  return showDialog<ReleaseAsset>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final s = S.of(context);
        return AlertDialog(
          title: Text(s.chooseFile),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.chooseFileHint),
                  const SizedBox(height: 8),
                  AssetPicker(
                    assets: repo.latest!.assets,
                    selected: choice?.name,
                    onSelect: (a) => setState(() => choice = a),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
            FilledButton(onPressed: choice == null ? null : () => Navigator.pop(context, choice), child: Text(s.save)),
          ],
        );
      },
    ),
  );
}
