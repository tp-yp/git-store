import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/models.dart';
import 'strings.dart';

enum ShelfKind { all, category, archive }

/// The part of the list that is shown. The [category] is empty for "general".
typedef Shelf = ({ShelfKind kind, String category});

const allShelf = (kind: ShelfKind.all, category: '');
const archiveShelf = (kind: ShelfKind.archive, category: '');
Shelf categoryShelf(String name) => (kind: ShelfKind.category, category: name);

bool onShelf(Shelf shelf, TrackedRepo r) => switch (shelf.kind) {
  ShelfKind.all => !r.archived,
  ShelfKind.archive => r.archived,
  ShelfKind.category => !r.archived && r.category == shelf.category,
};

String shelfTitle(Shelf shelf, S s) => switch (shelf.kind) {
  ShelfKind.all => s.allRepos,
  ShelfKind.archive => s.archive,
  ShelfKind.category => shelf.category.isEmpty ? s.general : shelf.category,
};

/// The categories, with the number of repositories in each.
class Sidebar extends StatelessWidget {
  const Sidebar({super.key, required this.controller, required this.shelf, required this.onSelect, required this.onSort});

  final AppController controller;
  final Shelf shelf;
  final ValueChanged<Shelf> onSelect;
  final VoidCallback? onSort;

  Future<void> _rename(BuildContext context, String name) async {
    final to = await askCategoryName(context, controller, name: name);
    if (to == null || to == name) return;
    controller.renameCategory(name, to);
    if (shelf == categoryShelf(name)) onSelect(categoryShelf(to));
  }

  Future<void> _delete(BuildContext context, String name) async {
    final s = S.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.deleteCategoryAsk(name)),
        content: Text(s.deleteCategoryBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(s.delete)),
        ],
      ),
    );
    if (yes ?? false) controller.removeCategory(name);
  }

  Widget _tile(BuildContext context, Shelf to, IconData icon, {Widget? menu}) {
    final c = Theme.of(context).colorScheme;
    final s = S.of(context);
    final repos = controller.repos.where((r) => onShelf(to, r));
    return ListTile(
      dense: true,
      minTileHeight: 46,
      contentPadding: EdgeInsetsDirectional.only(start: 14, end: menu == null ? 16 : 2),
      horizontalTitleGap: 12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      selected: to == shelf,
      selectedTileColor: c.primaryContainer,
      selectedColor: c.onPrimaryContainer,
      leading: Icon(icon, size: 21),
      title: Text(
        shelfTitle(to, s),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14.5, fontWeight: to == shelf ? FontWeight.w600 : FontWeight.w400),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (repos.any(controller.hasUpdate)) ...[
            Icon(Icons.circle, size: 9, color: c.tertiary, semanticLabel: s.chipUpdate),
            const SizedBox(width: 8),
          ],
          Text('${repos.length}', style: const TextStyle(fontSize: 13)),
          ?menu,
        ],
      ),
      onTap: () => onSelect(to),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 24),
        children: [
          _tile(context, allShelf, Icons.apps),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 16, 0, 4),
            child: Text(s.categories, style: TextStyle(fontSize: 12.5, color: c.onSurfaceVariant)),
          ),
          for (final name in controller.categories)
            _tile(
              context,
              categoryShelf(name),
              Icons.folder_outlined,
              menu: PopupMenuButton<VoidCallback>(
                tooltip: s.more,
                iconSize: 19,
                onSelected: (f) => f(),
                itemBuilder: (_) => [
                  PopupMenuItem(value: () => _rename(context, name), child: Text(s.rename)),
                  PopupMenuItem(value: () => _delete(context, name), child: Text(s.delete)),
                ],
              ),
            ),
          _tile(context, categoryShelf(''), Icons.inbox_outlined),
          ListTile(
            dense: true,
            minTileHeight: 46,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
            horizontalTitleGap: 12,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            leading: Icon(Icons.add, size: 21, color: c.primary),
            title: Text(s.newCategory, style: TextStyle(fontSize: 14.5, color: c.primary)),
            onTap: () async {
              final name = await askCategoryName(context, controller);
              if (name != null) controller.addCategory(name);
            },
          ),
          const Divider(height: 24),
          _tile(context, archiveShelf, Icons.archive_outlined),
          if (onSort != null)
            ListTile(
              dense: true,
              minTileHeight: 46,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              horizontalTitleGap: 12,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              leading: const Icon(Icons.checklist, size: 21),
              title: Text(s.sortMode, style: const TextStyle(fontSize: 14.5)),
              onTap: onSort,
            ),
        ],
      ),
    );
  }
}

/// Asks for the name of a new category, or for another one instead of [name].
Future<String?> askCategoryName(BuildContext context, AppController controller, {String name = ''}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(controller: controller, name: name),
    );

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.controller, required this.name});
  final AppController controller;
  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.name);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final s = S.of(context);
    final name = _text.text.trim();
    if (name.isEmpty) return;
    final taken = [...widget.controller.categories.where((c) => c != widget.name), s.general, s.allRepos, s.archive];
    if (taken.any((t) => t.toLowerCase() == name.toLowerCase())) {
      setState(() => _error = s.categoryExists);
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(widget.name.isEmpty ? s.newCategory : s.rename),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: 40,
        onSubmitted: (_) => _done(),
        decoration: InputDecoration(labelText: s.categoryName, errorText: _error, counterText: ''),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(onPressed: _done, child: Text(s.save)),
      ],
    );
  }
}

/// Returns the picked category, empty for "general", or null when cancelled.
Future<String?> pickCategory(BuildContext context, AppController controller, {String? current}) async {
  final s = S.of(context);
  const create = '\n';
  final picked = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(s.moveTo),
      children: [
        for (final name in [...controller.categories, ''])
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: Icon(name.isEmpty ? Icons.inbox_outlined : Icons.folder_outlined),
            title: Text(name.isEmpty ? s.general : name),
            trailing: name == current ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(context, name),
          ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading: const Icon(Icons.add),
          title: Text(s.newCategory),
          onTap: () => Navigator.pop(context, create),
        ),
      ],
    ),
  );
  if (picked != create || !context.mounted) return picked == create ? null : picked;
  final name = await askCategoryName(context, controller);
  if (name != null) controller.addCategory(name);
  return name;
}
