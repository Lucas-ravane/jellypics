// lib/shared/selection_notifier.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/media/unified_media_item.dart';

class SelectionState {
  final bool isSelecting;
  final Set<String> selectedIds;
  final List<UnifiedMediaItem> selectedItems;

  const SelectionState({
    this.isSelecting = false,
    this.selectedIds = const {},
    this.selectedItems = const [],
  });

  int get count => selectedIds.length;
  bool isSelected(String id) => selectedIds.contains(id);

  SelectionState copyWith({
    bool? isSelecting,
    Set<String>? selectedIds,
    List<UnifiedMediaItem>? selectedItems,
  }) => SelectionState(
    isSelecting: isSelecting ?? this.isSelecting,
    selectedIds: selectedIds ?? this.selectedIds,
    selectedItems: selectedItems ?? this.selectedItems,
  );
}

class SelectionNotifier extends Notifier<SelectionState> {
  @override
  SelectionState build() => const SelectionState();

  void startSelection(UnifiedMediaItem item) {
    state = SelectionState(
      isSelecting: true,
      selectedIds: {item.id},
      selectedItems: [item],
    );
  }

  void toggle(UnifiedMediaItem item) {
    if (!state.isSelecting) return;
    final ids = Set<String>.from(state.selectedIds);
    final items = List<UnifiedMediaItem>.from(state.selectedItems);
    if (ids.contains(item.id)) {
      ids.remove(item.id);
      items.removeWhere((i) => i.id == item.id);
    } else {
      ids.add(item.id);
      items.add(item);
    }
    state = ids.isEmpty
        ? const SelectionState()
        : state.copyWith(selectedIds: ids, selectedItems: items);
  }

  void selectAll(List<UnifiedMediaItem> items) {
    state = SelectionState(
      isSelecting: true,
      selectedIds: items.map((i) => i.id).toSet(),
      selectedItems: List.from(items),
    );
  }

  void clear() => state = const SelectionState();
}

final selectionProvider =
    NotifierProvider<SelectionNotifier, SelectionState>(SelectionNotifier.new);
