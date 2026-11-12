// Saving as you type, and what happens when the file changes on disk meanwhile.
part of 'document_editor_view_model.dart';

/// How saving is going, and the state it needs.
extension EditorSaving on DocumentEditorViewModel {
  /// Recomputes the body from the blocks; a change is something to save.
  void _sync() {
    // An empty block being edited is not written: it is only somewhere to type, and would be extra blank lines.
    final a = active;
    final body = (a != null && a < doc.blocks.length && doc.blocks[a].text.isEmpty ? doc.remove(a) : doc).join();
    if (body == _latest) return;
    _latest = body;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), save);
    _dirty = true;
    if (!external && status != SaveState.editing) {
      status = SaveState.editing;
      notifyListeners();
    }
  }

  /// Writes what is pending now (⌘S, leaving the editor). The write carries the hash the text was read from, so a
  /// file changed by someone else meanwhile is never overwritten: that becomes [external] instead.
  Future<void> save() async {
    _debounce?.cancel();
    if (!_dirty || _saving || external) return;
    final body = _latest;
    _saving = true;
    status = SaveState.saving;
    notifyListeners();
    final r = await repository.apply(WriteBody(path, body, baseHash: _hash), history: false, announce: false);
    _saving = false;
    switch (r) {
      case Applied():
        _hash = _note?.hash ?? _hash;
        if (_latest == body) {
          _dirty = false;
          status = SaveState.saved;
          notifyListeners();
        } else {
          unawaited(save()); // typed while saving
        }
      case Rejected(:final problem) when problem.code == 'note-changed':
        external = true;
        status = SaveState.failed;
        notifyListeners();
      case Rejected() || Conflict():
        status = SaveState.failed;
        notifyListeners();
    }
  }

  /// The note changed in the workspace: our own save landing is not news; anything else is adopted when nothing is
  /// unsaved, or offered as a choice ([external]) when something is.
  void _onRepository() {
    if (_saving) return;
    final n = _note;
    if (n == null || n.hash == _hash) return;
    if (_dirty) {
      external = true;
      notifyListeners();
    } else {
      loadTheirs();
    }
  }

  /// Drops what is unsaved for the file as it is on disk.
  void loadTheirs() {
    final n = _note;
    if (n == null) return;
    _latest = noteBodyText(n);
    _hash = n.hash;
    doc = splitBlocks(_latest);
    active = null;
    selected = null;
    cell = null;
    menu = null;
    history.clear();
    _dirty = false;
    external = false;
    status = SaveState.saved;
    notifyListeners();
    if (writable && isBlankBody(_latest)) openTail();
  }

  /// Writes mine over the file as it is on disk now.
  void keepMine() {
    _hash = _note?.hash;
    external = false;
    notifyListeners();
    unawaited(save());
  }
}
