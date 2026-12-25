import 'package:material_ui/material_ui.dart';

import '../../domain/models/company.dart';

/// Search input with live ticker/company autocomplete suggestions.
class CompanySearchBar extends StatefulWidget {
  const CompanySearchBar({
    super.key,
    required this.query,
    required this.suggestions,
    required this.isSearching,
    required this.onQueryChanged,
    required this.onSubmitted,
    required this.onSuggestionSelected,
    required this.onCleared,
  });

  final String query;
  final List<Company> suggestions;
  final bool isSearching;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<Company> onSuggestionSelected;
  final VoidCallback onCleared;

  @override
  State<CompanySearchBar> createState() => _CompanySearchBarState();
}

class _CompanySearchBarState extends State<CompanySearchBar> {
  late final TextEditingController _textController;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.query);
  }

  @override
  void didUpdateWidget(covariant CompanySearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != _textController.text && !_focusNode.hasFocus) {
      _textController.value = TextEditingValue(
        text: widget.query,
        selection: TextSelection.collapsed(offset: widget.query.length),
      );
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showSuggestions =
        _focusNode.hasFocus && widget.suggestions.isNotEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _textController,
          focusNode: _focusNode,
          autofocus: true,
          stylusHandwritingEnabled: false,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search ticker or company (e.g. AAPL or Apple)',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _buildSuffixIcon(),
          ),
          onChanged: widget.onQueryChanged,
          onSubmitted: (value) {
            _focusNode.unfocus();
            widget.onSubmitted(value);
          },
        ),
        if (showSuggestions)
          Container(
            margin: const EdgeInsets.only(top: 6),
            constraints: const BoxConstraints(maxHeight: 280),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.colorScheme.outlineVariant),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: widget.suggestions.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final company = widget.suggestions[index];
                  return ListTile(
                    dense: true,
                    leading: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        company.ticker,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    title: Text(
                      company.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      'CIK ${company.cik10}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    onTap: () {
                      _focusNode.unfocus();
                      widget.onSuggestionSelected(company);
                    },
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  Widget? _buildSuffixIcon() {
    if (widget.isSearching) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_textController.text.isEmpty) return null;

    return IconButton(
      tooltip: 'Clear search',
      icon: const Icon(Icons.clear),
      onPressed: () {
        _textController.clear();
        widget.onCleared();
        _focusNode.requestFocus();
      },
    );
  }
}
