import 'package:flutter/material.dart';

/// Compact, responsive pagination bar matching the standard ServNex design.
///
/// Displays `<start>–<end> of <total> <itemLabel>` on the left and
/// Previous / Next controls on the right.
class CompactPaginationBar extends StatelessWidget {
  final int currentPage;
  final int totalPages;
  final int startIndex;
  final int endIndex;
  final int totalCount;
  final String itemLabel;
  final ValueChanged<int> onPageChanged;
  final Color? primaryColor;
  final EdgeInsetsGeometry padding;
  final BoxDecoration? decoration;

  const CompactPaginationBar({
    super.key,
    required this.currentPage,
    required this.totalPages,
    required this.startIndex,
    required this.endIndex,
    required this.totalCount,
    required this.onPageChanged,
    this.itemLabel = 'items',
    this.primaryColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.decoration = const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
    ),
  });

  @override
  Widget build(BuildContext context) {
    final brandColor = primaryColor ?? Theme.of(context).primaryColor;
    final hasPrev = currentPage > 1;
    final hasNext = currentPage < totalPages;
    final displayStart = totalCount == 0 ? 0 : startIndex + 1;

    return Container(
      width: double.infinity,
      padding: padding,
      decoration: decoration,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$displayStart–$endIndex of $totalCount $itemLabel',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF475569),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            enabled: hasPrev,
            label: 'Previous page',
            child: InkWell(
              onTap: hasPrev ? () => onPageChanged(currentPage - 1) : null,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: hasPrev
                        ? const Color(0xFFCBD5E1)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.chevron_left_rounded,
                  size: 20,
                  color: hasPrev
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFCBD5E1),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: hasNext ? () => onPageChanged(currentPage + 1) : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: brandColor,
              disabledBackgroundColor: const Color(0xFFE2E8F0),
              foregroundColor: Colors.white,
              disabledForegroundColor: const Color(0xFF94A3B8),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Next',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                SizedBox(width: 4),
                Icon(Icons.arrow_forward_rounded, size: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
