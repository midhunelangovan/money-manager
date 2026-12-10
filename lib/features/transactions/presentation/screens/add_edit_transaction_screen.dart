import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../../core/navigation/navigation_service.dart';
import '../../../../core/services/attachment_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utilities/app_logger.dart';
import '../../../../core/utilities/app_snack_bar.dart';
import '../../../../core/utilities/date_formatter.dart';
import '../../../../core/utilities/focus_utils.dart';
import '../../../../core/utilities/id_generator.dart';
import '../../../../core/utilities/indian_number_formatter.dart';
import '../../../../core/utilities/money.dart';
import '../../../../core/widgets/app_bottom_button.dart';
import '../../../../core/widgets/app_category_icon.dart';
import '../../../../core/widgets/app_header.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/calculator_dialog.dart';
import '../../../../core/widgets/photo_preview_dialog.dart';
import '../../../../core/widgets/transaction_type_tabs.dart';
import '../../../accounts/presentation/providers/account_provider.dart';
import '../../../categories/domain/entities/category.dart';
import '../../../categories/presentation/providers/category_provider.dart';
import '../../../categories/presentation/screens/categories_screen.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../../transfers/domain/entities/transfer.dart';
import '../../../transfers/presentation/providers/transfer_provider.dart';
import '../../domain/entities/audit_log.dart';
import '../../domain/entities/transaction.dart';
import '../../domain/services/transaction_ux_helpers.dart';
import '../providers/transaction_provider.dart';

enum EntryMode { expense, income, transfer }

class AddEditTransactionScreen extends StatefulWidget {
  final Transaction? initialTransaction;
  final Transfer? initialTransfer;
  final LedgerItem? transaction;
  final EntryMode initialMode;
  final String? initialAccountId;
  final DateTime? initialDate;
  final bool isDuplicate;

  const AddEditTransactionScreen({
    super.key,
    this.initialTransaction,
    this.initialTransfer,
    this.transaction,
    this.initialMode = EntryMode.expense,
    this.initialAccountId,
    this.initialDate,
    this.isDuplicate = false,
  });

  @override
  State<AddEditTransactionScreen> createState() => _AddEditTransactionScreenState();
}

class _AddEditTransactionScreenState extends State<AddEditTransactionScreen> {
  late EntryMode _mode;
  late TextEditingController _amountController;
  late TextEditingController _descriptionController;
  late DateTime _selectedDate;
  late FocusNode _amountFocusNode;
  late FocusNode _noteFocusNode;
  String? _noteSuggestion;
  Future<List<TransactionAuditLog>>? _auditLogsFuture;

  String? _selectedAccountId;
  String? _selectedDestinationAccountId;
  String? _selectedCategoryId;
  List<String> _receiptPaths = [];
  bool _isSaving = false;
  DateTime? _createdAt;

  // Tracking baseline snapshot to detect unsaved changes
  late EntryMode _initialMode;
  late String _initialAmountText;
  late String _initialDescriptionText;
  late DateTime _initialDate;
  String? _initialAccountId;
  String? _initialDestinationAccountId;
  String? _initialCategoryId;
  List<String> _initialReceiptPaths = [];
  bool _isSaved = false;
  bool _isShowingDiscardDialog = false;

  @override
  void initState() {
    super.initState();
    _amountFocusNode = FocusNode();
    _noteFocusNode = FocusNode();
    _noteFocusNode = FocusNode();
    _noteFocusNode = FocusNode();

    // Determine Mode & pre-populate
    if (widget.transaction != null) {
      final t = widget.transaction!;
      if (t.type == LedgerItemType.transfer) {
        _mode = EntryMode.transfer;
      } else if (t.type == LedgerItemType.income) {
        _mode = EntryMode.income;
      } else {
        _mode = EntryMode.expense;
      }
      _amountController = TextEditingController(
        text: t.amountUnits > 0
            ? IndianNumberFormatter.formatUnits(t.amountUnits, includeDecimals: true, trimZeroDecimals: false)
            : '',
      );
      final comment = (t.notes != null && t.notes!.trim().isNotEmpty)
          ? t.notes!.trim()
          : ((t.description.isNotEmpty &&
              t.description != (t.categoryName ?? '') &&
              t.description != 'Transfer' &&
              t.description != 'Imported' &&
              t.description != 'Imported Transfer')
              ? t.description
              : '');
      _descriptionController = TextEditingController(text: comment);
      _selectedDate = t.date;
      _selectedAccountId = t.accountId;
      _selectedDestinationAccountId = t.destinationAccountId;
      _selectedCategoryId = t.categoryId;
      _receiptPaths = List.from(t.receiptPaths);
      _createdAt = t.createdAt;
    } else if (widget.initialTransfer != null) {
      final tr = widget.initialTransfer!;
      _mode = EntryMode.transfer;
      _amountController = TextEditingController(
        text: tr.amount.units > 0
            ? IndianNumberFormatter.formatUnits(tr.amount.units, includeDecimals: true, trimZeroDecimals: false)
            : '',
      );
      final comment = (tr.description.isNotEmpty && tr.description != 'Transfer' && tr.description != 'Imported Transfer') ? tr.description : '';
      _descriptionController = TextEditingController(text: comment);
      _selectedDate = tr.date;
      _selectedAccountId = tr.fromAccountId;
      _selectedDestinationAccountId = tr.toAccountId;
      _receiptPaths = tr.receiptPath != null && tr.receiptPath!.isNotEmpty
          ? tr.receiptPath!.split('|').where((s) => s.trim().isNotEmpty).toList()
          : [];
      _createdAt = tr.createdAt;
    } else if (widget.initialTransaction != null) {
      final tx = widget.initialTransaction!;
      _mode = tx.transactionType == CategoryType.income ? EntryMode.income : EntryMode.expense;
      _amountController = TextEditingController(
        text: tx.amount.units > 0
            ? IndianNumberFormatter.formatUnits(tx.amount.units, includeDecimals: true, trimZeroDecimals: false)
            : '',
      );
      final comment = (tx.notes != null && tx.notes!.trim().isNotEmpty)
          ? tx.notes!.trim()
          : ((tx.description.isNotEmpty && tx.description != (tx.categoryName ?? '') && tx.description != 'Imported')
              ? tx.description
              : '');
      _descriptionController = TextEditingController(text: comment);
      _selectedDate = tx.date;
      _selectedAccountId = tx.accountId;
      _selectedCategoryId = tx.categoryId;
      _receiptPaths = List.from(tx.receiptPaths);
      _createdAt = tx.createdAt;
    } else {
      _mode = widget.initialMode;
      _amountController = TextEditingController();
      _descriptionController = TextEditingController();
      _selectedDate = widget.initialDate ?? DateTime.now();
      _selectedAccountId = widget.initialAccountId;
      _receiptPaths = [];
      _createdAt = DateTime.now();
    }

    // Capture initial snapshot
    if (widget.isDuplicate) {
      _selectedDate = DateTime.now();
      _createdAt = DateTime.now();
      _receiptPaths = [];
    }

    _initialMode = _mode;
    _initialAmountText = _amountController.text.trim();
    _initialDescriptionText = _descriptionController.text.trim();
    _initialDate = _selectedDate;
    _initialAccountId = _selectedAccountId;
    _initialDestinationAccountId = _selectedDestinationAccountId;
    _initialCategoryId = _selectedCategoryId;
    _initialReceiptPaths = List.from(_receiptPaths);

    _descriptionController.addListener(_refreshNoteSuggestion);
    _noteFocusNode.addListener(_refreshNoteSuggestion);

    if (_isEditing && _mode != EntryMode.transfer) {
      final txId = widget.transaction?.id ?? widget.initialTransaction?.id;
      if (txId != null) {
        _auditLogsFuture = context
            .read<TransactionProvider>()
            .repository
            .getAuditLogsForTransaction(txId);
      }
    }
  }

  void _refreshNoteSuggestion() {
    if (!mounted) return;
    if (!_noteFocusNode.hasFocus) {
      if (_noteSuggestion != null) {
        setState(() => _noteSuggestion = null);
      }
      return;
    }
    final history = context.read<TransactionProvider>().allLedgerItems;
    final next = NoteSuggestionEngine.bestSuggestion(
      input: _descriptionController.text,
      history: history,
    );
    if (next != _noteSuggestion) {
      setState(() => _noteSuggestion = next);
    }
  }

  void _applyNoteSuggestion(String suggestion) {
    _descriptionController.value = TextEditingValue(
      text: suggestion,
      selection: TextSelection.collapsed(offset: suggestion.length),
    );
    setState(() => _noteSuggestion = null);
  }

  void _openDuplicateTransaction() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddEditTransactionScreen(
          transaction: widget.transaction,
          initialTransaction: widget.initialTransaction,
          initialTransfer: widget.initialTransfer,
          isDuplicate: true,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _descriptionController.removeListener(_refreshNoteSuggestion);
    _noteFocusNode.removeListener(_refreshNoteSuggestion);
    _noteFocusNode.dispose();
    _amountFocusNode.dispose();
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  bool get _isEditing =>
      !widget.isDuplicate &&
      (widget.transaction != null ||
          widget.initialTransaction != null ||
          widget.initialTransfer != null);

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  /// Determines whether the user has entered or modified details in the form.
  bool get _isDirty {
    if (_isSaved) return false;
    final currentAmountClean = IndianNumberFormatter.clean(_amountController.text);
    final initialAmountClean = IndianNumberFormatter.clean(_initialAmountText);

    if (!_isEditing) {
      final hasAmount = currentAmountClean.isNotEmpty &&
          (double.tryParse(currentAmountClean) ?? 0.0) > 0;
      final hasDescription = _descriptionController.text.trim().isNotEmpty;
      final hasCategory = _selectedCategoryId != null;
      final hasReceipt = _receiptPaths.isNotEmpty;
      final modeChanged = _mode != _initialMode;
      final dateChanged = !_isSameDay(_selectedDate, _initialDate);
      final accountChanged = _initialAccountId != null && _selectedAccountId != _initialAccountId;
      final destAccountChanged = _selectedDestinationAccountId != null;

      return hasAmount ||
          hasDescription ||
          hasCategory ||
          hasReceipt ||
          modeChanged ||
          dateChanged ||
          accountChanged ||
          destAccountChanged;
    } else {
      final amountChanged = currentAmountClean != initialAmountClean;
      final descChanged = _descriptionController.text.trim() != _initialDescriptionText;
      final modeChanged = _mode != _initialMode;
      final catChanged = _selectedCategoryId != _initialCategoryId;
      final accChanged = _selectedAccountId != _initialAccountId;
      final destAccChanged = _selectedDestinationAccountId != _initialDestinationAccountId;
      final dateChanged = !_isSameDay(_selectedDate, _initialDate);
      final receiptChanged = _receiptPaths.join('|') != _initialReceiptPaths.join('|');

      return amountChanged ||
          descChanged ||
          modeChanged ||
          catChanged ||
          accChanged ||
          destAccChanged ||
          dateChanged ||
          receiptChanged;
    }
  }

  Future<bool> _onWillPop() async {
    if (!_isDirty || _isSaved) return true;
    if (_isShowingDiscardDialog) return false;
    _isShowingDiscardDialog = true;
    try {
      final shouldDiscard = await DiscardChangesDialog.show(context);
      return shouldDiscard == true;
    } finally {
      _isShowingDiscardDialog = false;
    }
  }

  Future<void> _confirmDeleteTransaction() async {
    if (!_isEditing || _isSaving) return;
    final catProvider = context.read<CategoryProvider>();
    final cat = catProvider.categories.where((c) => c.id == _selectedCategoryId).firstOrNull;
    final accProvider = context.read<AccountProvider>();
    final account = accProvider.accounts.where((a) => a.id == _selectedAccountId).firstOrNull;

    final parsedAmount = (double.tryParse(_amountController.text.trim()) ?? 0.0);
    final amount = Money.fromUnits((parsedAmount * 100).round());

    final confirmed = await TransactionDeleteConfirmationDialog.show(
      context,
      amount: amount,
      accountName: account?.name ?? 'Account',
      categoryName: cat?.name ?? (_mode == EntryMode.income ? 'Income' : (_mode == EntryMode.expense ? 'Expense' : 'Transfer')),
      date: _selectedDate,
      description: _descriptionController.text.trim(),
    );

    if (confirmed == true && mounted) {
      final txProvider = context.read<TransactionProvider>();
      final transferProvider = context.read<TransferProvider>();

      final txId = widget.transaction?.id ?? widget.initialTransaction?.id;
      final transferId = widget.transaction?.id ?? widget.initialTransfer?.id;

      setState(() => _isSaving = true);
      AppLogger.log('KALS_TXN_NAV', 'Starting delete transaction: mode=$_mode, txId=$txId, transferId=$transferId');

      try {
        if (_mode == EntryMode.transfer && transferId != null) {
          await transferProvider.deleteTransfer(transferId);
        } else if (txId != null) {
          await txProvider.deleteTransaction(txId);
        }

        await accProvider.loadAccounts();
        await txProvider.loadLedger();

        _isSaved = true;
        if (mounted) {
          final route = ModalRoute.of(context);
          if (route != null && route.isCurrent) {
            AppLogger.log('KALS_TXN_NAV', 'Popping AddEditTransactionScreen after successful delete');
            Navigator.of(context).pop(true);
          } else {
            AppLogger.log('KALS_TXN_NAV', 'AddEditTransactionScreen is no longer current; skipped delete pop');
          }
          final rootContext = MainNavigationService.navigatorKey.currentContext;
          if (rootContext != null && rootContext.mounted) {
            final entryLabel = _mode == EntryMode.income
                ? 'Income'
                : (_mode == EntryMode.expense ? 'Expense' : 'Transfer');
            AppSnackBar.showSuccess(rootContext, '$entryLabel deleted successfully.');
          }
        }
      } catch (e) {
        if (mounted) {
          AppSnackBar.showError(context, 'Failed to delete transaction: $e');
        }
      } finally {
        if (mounted) setState(() => _isSaving = false);
      }
    }
  }


  LedgerTabType get _tabType {
    switch (_mode) {
      case EntryMode.expense:
        return LedgerTabType.expenses;
      case EntryMode.income:
        return LedgerTabType.income;
      case EntryMode.transfer:
        return LedgerTabType.transfer;
    }
  }

  void _onTabChanged(LedgerTabType tab) {
    setState(() {
      switch (tab) {
        case LedgerTabType.expenses:
          _mode = EntryMode.expense;
          _selectedCategoryId = null;
          break;
        case LedgerTabType.income:
          _mode = EntryMode.income;
          _selectedCategoryId = null;
          break;
        case LedgerTabType.transfer:
          _mode = EntryMode.transfer;
          break;
        case LedgerTabType.all:
          _mode = EntryMode.expense;
          _selectedCategoryId = null;
          break;
      }
    });
  }

  void _openCalculator() async {
    FocusUtils.unfocus();
    final currentVal = IndianNumberFormatter.parseToDouble(_amountController.text);
    final result = await CalculatorDialog.show(context, initialValue: currentVal);
    if (result != null && mounted) {
      setState(() {
        _amountController.text = IndianNumberFormatter.formatAmount(
          result,
          trimZeroDecimals: result.truncateToDouble() == result,
        );
      });
    }
  }

  void _openDatePicker() async {
    FocusUtils.unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _selectedDate.hour,
          _selectedDate.minute,
        );
      });
    }
  }

  void _showAllCategoriesSheet(List<Category> allCategories) async {
    FocusUtils.unfocus();
    final selected = await Navigator.of(context).push<Category>(
      MaterialPageRoute(
        builder: (_) => CategoriesScreen(
          isPickerMode: true,
          initialType: _mode == EntryMode.income ? CategoryType.income : CategoryType.expense,
          selectedCategoryId: _selectedCategoryId,
        ),
      ),
    );
    if (selected != null && mounted) {
      setState(() {
        _selectedCategoryId = selected.id;
        if (selected.type == CategoryType.income) {
          _mode = EntryMode.income;
        } else if (selected.type == CategoryType.expense) {
          _mode = EntryMode.expense;
        }
      });
    }
  }

  void _showAccountPicker(BuildContext context, bool isDestination) {
    FocusUtils.unfocus();
    final accountProvider = context.read<AccountProvider>();
    final accounts = accountProvider.accountsWithBalances;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurfaceCard : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Text(
                    isDestination ? 'Select Destination Account' : 'Select Account',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                ),
                Divider(color: isDark ? AppColors.darkBorderSubtle : null),
                Expanded(
                  child: ListView.builder(
                    itemCount: accounts.length,
                    itemBuilder: (ctx, idx) {
                      final accWithBal = accounts[idx];
                      final acc = accWithBal.account;
                      final isSelected = isDestination
                          ? acc.id == _selectedDestinationAccountId
                          : acc.id == _selectedAccountId;
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isDark ? AppColors.darkSurfaceElevated : AppColors.primaryContainer,
                          child: Icon(
                            Icons.account_balance_rounded,
                            color: isDark ? Theme.of(context).colorScheme.primary : AppColors.primary,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          acc.name,
                          style: TextStyle(
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                            color: isSelected
                                ? (isDark ? AppColors.darkPrimary : AppColors.primary)
                                : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
                          ),
                        ),
                        subtitle: Text(
                          accWithBal.calculatedBalance.format(),
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                          ),
                        ),
                        trailing: isSelected
                            ? Icon(Icons.check_rounded, color: isDark ? AppColors.darkPrimary : AppColors.primary)
                            : null,
                        onTap: () {
                          setState(() {
                            if (isDestination) {
                              _selectedDestinationAccountId = acc.id;
                            } else {
                              _selectedAccountId = acc.id;
                            }
                          });
                          Navigator.pop(ctx);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showImagePickerOptions(BuildContext context, {int? replaceIndex}) {
    FocusUtils.unfocus();
    if (_receiptPaths.length >= 3 && replaceIndex == null) {
      AppSnackBar.showInfo(context, 'Maximum 3 photos allowed.');
      return;
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      backgroundColor: isDark ? AppColors.darkSurfaceCard : Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Text(
                  replaceIndex != null ? 'Change Photo' : 'Attach Photo',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
              ),
              Divider(color: isDark ? AppColors.darkBorderSubtle : null),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: isDark ? AppColors.darkSurfaceElevated : AppColors.primaryContainer,
                  child: Icon(Icons.photo_camera_rounded, color: isDark ? theme.colorScheme.primary : AppColors.primary),
                ),
                title: Text(
                  'Take Photo (Camera)',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final path = await AttachmentService.pickAndSaveImage(ImageSource.camera);
                  if (path != null && mounted) {
                    setState(() {
                      if (replaceIndex != null && replaceIndex < _receiptPaths.length) {
                        _receiptPaths[replaceIndex] = path;
                      } else if (_receiptPaths.length < 3) {
                        _receiptPaths.add(path);
                      }
                    });
                  }
                },
              ),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: isDark ? AppColors.darkSurfaceElevated : AppColors.primaryContainer,
                  child: Icon(Icons.photo_library_rounded, color: isDark ? theme.colorScheme.primary : AppColors.primary),
                ),
                title: Text(
                  'Choose from Gallery',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final path = await AttachmentService.pickAndSaveImage(ImageSource.gallery);
                  if (path != null && mounted) {
                    setState(() {
                      if (replaceIndex != null && replaceIndex < _receiptPaths.length) {
                        _receiptPaths[replaceIndex] = path;
                      } else if (_receiptPaths.length < 3) {
                        _receiptPaths.add(path);
                      }
                    });
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_isSaving) {
      AppLogger.log('KALS_TXN_NAV', 'Duplicate _save() blocked: save already in progress');
      return;
    }

    final amountText = _amountController.text.trim();
    if (amountText.isEmpty) {
      AppSnackBar.showError(context, 'Please enter an amount.');
      return;
    }

    final amountUnits = IndianNumberFormatter.parseToUnits(amountText);
    if (amountUnits <= 0) {
      AppSnackBar.showError(context, 'Please enter a valid positive amount.');
      return;
    }

    if (_selectedAccountId == null) {
      AppSnackBar.showError(context, 'Please select an account.');
      return;
    }

    if (_mode == EntryMode.transfer) {
      if (_selectedDestinationAccountId == null) {
        AppSnackBar.showError(context, 'Please select a destination account.');
        return;
      }
      if (_selectedAccountId == _selectedDestinationAccountId) {
        AppSnackBar.showError(context, 'Source and destination accounts must be different.');
        return;
      }
    } else {
      if (_selectedCategoryId == null) {
        AppSnackBar.showError(context, 'Please select a category.');
        return;
      }
    }

    setState(() => _isSaving = true);
    AppLogger.log('KALS_TXN_NAV', 'Started transaction save operation: mode=$_mode');

    try {
      final money = Money.fromUnits(amountUnits);
      final desc = _descriptionController.text.trim();
      final combinedReceiptPath = _receiptPaths.isEmpty ? null : _receiptPaths.join('|');

      final accProvider = context.read<AccountProvider>();
      final catProvider = context.read<CategoryProvider>();
      final txProvider = context.read<TransactionProvider>();
      final transferProvider = context.read<TransferProvider>();

      String? savedTxId;
      String? savedTransferId;

      if (_mode == EntryMode.transfer) {
        final transferId = widget.initialTransfer?.id ?? widget.transaction?.id ?? IdGenerator.uuid();
        savedTransferId = transferId;
        final originalCreatedAt = _createdAt ?? DateTime.now();

        final transfer = Transfer(
          id: transferId,
          fromAccountId: _selectedAccountId!,
          toAccountId: _selectedDestinationAccountId!,
          amount: money,
          date: _selectedDate,
          description: desc.isNotEmpty ? desc : 'Transfer',
          receiptPath: combinedReceiptPath,
          createdAt: originalCreatedAt,
          updatedAt: DateTime.now(),
        );

        if (_isEditing) {
          await transferProvider.updateTransfer(transfer);
        } else {
          await transferProvider.createTransfer(transfer);
        }
      } else {
        final categoryType = _mode == EntryMode.income ? CategoryType.income : CategoryType.expense;
        final txId = widget.initialTransaction?.id ?? widget.transaction?.id ?? IdGenerator.uuid();
        savedTxId = txId;
        final originalCreatedAt = _createdAt ?? DateTime.now();
        final cat = catProvider.categories.where((c) => c.id == _selectedCategoryId).firstOrNull;

        final tx = Transaction(
          id: txId,
          transactionType: categoryType,
          accountId: _selectedAccountId!,
          categoryId: _selectedCategoryId!,
          amount: money,
          date: _selectedDate,
          description: desc.isNotEmpty ? desc : (cat?.name ?? 'Transaction'),
          notes: desc.isNotEmpty ? desc : null,
          receiptPath: combinedReceiptPath,
          createdAt: originalCreatedAt,
          updatedAt: DateTime.now(),
        );

        if (_isEditing) {
          await txProvider.updateTransaction(tx);
        } else {
          await txProvider.createTransaction(tx);
        }
      }

      if (mounted) {
        final isNewEntry = !_isEditing;
        final entryLabel = _mode == EntryMode.expense
            ? 'Expense'
            : (_mode == EntryMode.income ? 'Income' : 'Transfer');

        _isSaved = true;
        final route = ModalRoute.of(context);
        if (route != null && route.isCurrent) {
          AppLogger.log('KALS_TXN_NAV', 'Popping AddEditTransactionScreen after successful save');
          Navigator.of(context).pop(true);
        } else {
          AppLogger.log('KALS_TXN_NAV', 'AddEditTransactionScreen is no longer current; skipped save pop');
        }
        accProvider.loadAccounts();
        txProvider.loadLedger();

        WidgetsBinding.instance.addPostFrameCallback((_) {
          final rootContext = MainNavigationService.navigatorKey.currentContext;
          if (rootContext != null && rootContext.mounted) {
            if (isNewEntry) {
              AppSnackBar.showSuccessWithUndo(
                rootContext,
                message: '$entryLabel added successfully.',
                onUndo: () async {
                  if (savedTxId != null) {
                    await txProvider.deleteTransaction(savedTxId);
                  } else if (savedTransferId != null) {
                    await transferProvider.deleteTransfer(savedTransferId);
                  }
                  await accProvider.loadAccounts();
                  await txProvider.loadLedger();

                  final currentCtx = MainNavigationService.navigatorKey.currentContext;
                  if (currentCtx != null && currentCtx.mounted) {
                    AppSnackBar.showInfo(currentCtx, '$entryLabel addition undone.');
                  }
                },
              );
            } else {
              AppSnackBar.showSuccess(
                rootContext,
                '$entryLabel updated successfully.',
              );
            }
          }
        });
      }
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Failed to save: $e');
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final settings = context.watch<SettingsProvider>();
    final currencyCode = settings.currencyCode;
    final accountProvider = context.watch<AccountProvider>();
    final categoryProvider = context.watch<CategoryProvider>();

    // Resolve default account if unselected
    if (_selectedAccountId == null && accountProvider.accounts.isNotEmpty) {
      String? defaultAccId;
      try {
        defaultAccId = settings.primaryAccountId;
      } catch (_) {}
      final isValidDefault = defaultAccId != null && accountProvider.accounts.any((a) => a.id == defaultAccId);
      _selectedAccountId = isValidDefault ? defaultAccId : accountProvider.accounts.first.id;
      _initialAccountId ??= _selectedAccountId;
    }

    final selectedAccount = accountProvider.accounts.where((a) => a.id == _selectedAccountId).firstOrNull;
    final selectedDestAccount = accountProvider.accounts.where((a) => a.id == _selectedDestinationAccountId).firstOrNull;

    // Filter and rank active categories for active mode (Expenses / Income)
    final activeCatType = _mode == EntryMode.income ? CategoryType.income : CategoryType.expense;
    final txHistory = context.watch<TransactionProvider>().allLedgerItems;
    final modeCategories = CategoryUsageRanker.rankCategories(
      categories: categoryProvider.categories,
      history: txHistory,
      type: activeCatType,
    );

    final gridItems = _buildWireframeCategories(modeCategories);

    return PopScope(
      canPop: !_isDirty || _isSaved,
      onPopInvokedWithResult: (didPop, result) async {
        AppLogger.log('KALS_TXN_NAV', 'AddEditTransactionScreen PopScope invoked: didPop=$didPop, isDirty=$_isDirty, isSaved=$_isSaved');
        if (didPop) return;
        final shouldDiscard = await _onWillPop();
        if (shouldDiscard && mounted) {
          _isSaved = true;
          final route = ModalRoute.of(context);
          if (route != null && route.isCurrent) {
            AppLogger.log('KALS_TXN_NAV', 'Popping AddEditTransactionScreen after discard confirmation');
            Navigator.of(context).pop();
          } else {
            AppLogger.log('KALS_TXN_NAV', 'AddEditTransactionScreen was already popped or not current; skipped discard pop');
          }
        }
      },
      child: Scaffold(
        backgroundColor: isDark ? AppColors.darkBackground : AppColors.lightBackground,
        body: Column(
          children: [
            // 1. Curved Brand Header with Integrated EXPENSES / INCOME Tabs
            AppHeader(
              title: _isEditing ? 'Edit Transaction' : 'Add Transactions',
              centerTitle: false,
              actions: [
                if (_isEditing)
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, color: Colors.white, size: 22),
                    tooltip: 'Duplicate Transaction',
                    onPressed: _openDuplicateTransaction,
                  ),
                if (_isEditing)
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 24),
                    tooltip: 'Delete Transaction',
                    onPressed: _confirmDeleteTransaction,
                  ),
              ],
              bottom: TransactionTypeTabs(
                selectedTab: _tabType,
                onTabSelected: _onTabChanged,
                isHeaderStyle: true,
                showTransfer: true,
                showAll: false,
              ),
            ),

          // Scrollable Form Body
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                children: [
                  // 2. Amount Entry Row (Minimal, centered, transparent background, thin underline)
                  Center(
                    child: Theme(
                      data: theme.copyWith(
                        inputDecorationTheme: const InputDecorationTheme(
                          filled: false,
                          fillColor: Colors.transparent,
                          focusColor: Colors.transparent,
                          hoverColor: Colors.transparent,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          focusedErrorBorder: InputBorder.none,
                        ),
                        textSelectionTheme: TextSelectionThemeData(
                          cursorColor: isDark ? AppColors.darkPrimary : AppColors.primary,
                          selectionColor: (isDark ? AppColors.darkPrimary : AppColors.primary).withValues(alpha: 0.2),
                          selectionHandleColor: isDark ? AppColors.darkPrimary : AppColors.primary,
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: isDark ? AppColors.darkBorder : const Color(0xFFD1D5DB),
                              width: 1.5,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Flexible(
                              child: IntrinsicWidth(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(minWidth: 32),
                                  child: TextField(
                                    controller: _amountController,
                                    focusNode: _amountFocusNode,
                                    autofocus: !_isEditing,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: [
                                      IndianNumberTextInputFormatter(maxDecimalDigits: 2),
                                    ],
                                    style: TextStyle(
                                      fontSize: 32,
                                      fontWeight: FontWeight.w700,
                                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                                      height: 1.15,
                                    ),
                                    textAlign: TextAlign.center,
                                    cursorColor: isDark ? AppColors.darkPrimary : AppColors.primary,
                                    cursorWidth: 2.0,
                                    cursorHeight: 36.0,
                                    cursorRadius: const Radius.circular(1.0),
                                    decoration: InputDecoration(
                                      filled: false,
                                      fillColor: Colors.transparent,
                                      focusColor: Colors.transparent,
                                      hoverColor: Colors.transparent,
                                      hintText: '0',
                                      hintStyle: TextStyle(
                                        fontSize: 32,
                                        fontWeight: FontWeight.w700,
                                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                                        height: 1.15,
                                      ),
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      disabledBorder: InputBorder.none,
                                      errorBorder: InputBorder.none,
                                      focusedErrorBorder: InputBorder.none,
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              currencyCode,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: isDark ? AppColors.darkPrimary : AppColors.primary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              icon: const Icon(Icons.calculate_rounded),
                              iconSize: 24,
                              color: isDark ? AppColors.darkPrimary : AppColors.primary,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              onPressed: _openCalculator,
                              tooltip: 'Calculator',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                const SizedBox(height: 24),

                // 3. Account Selector
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Account',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: () => _showAccountPicker(context, false),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Text(
                              selectedAccount?.name ?? 'Select Account',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: isDark ? AppColors.darkPrimary : AppColors.primary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.arrow_drop_down_rounded,
                              color: isDark ? AppColors.darkPrimary : AppColors.primary,
                              size: 24,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                // Destination Account if Transfer mode
                if (_mode == EntryMode.transfer) ...[
                  const SizedBox(height: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Destination Account',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: () => _showAccountPicker(context, true),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Text(
                                selectedDestAccount?.name ?? 'Select Destination Account',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? AppColors.darkPrimary : AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.arrow_drop_down_rounded,
                                color: isDark ? AppColors.darkPrimary : AppColors.primary,
                                size: 24,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 24),

                // 4. Categories Section Label & 4-Column Grid
                if (_mode != EntryMode.transfer) ...[
                  Text(
                    'Categories',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),

                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: gridItems.length,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.72,
                    ),
                    itemBuilder: (ctx, idx) {
                      final item = gridItems[idx];
                      final isSelected = !item.isMore && !item.isTransfer && item.categoryId != null && item.categoryId == _selectedCategoryId;
                      final brandTeal = isDark ? AppColors.darkPrimary : AppColors.primary;

                      return GestureDetector(
                        onTap: () {
                          if (item.isMore) {
                            _showAllCategoriesSheet(modeCategories);
                          } else if (item.isTransfer) {
                            setState(() => _mode = EntryMode.transfer);
                          } else if (item.categoryId != null) {
                            setState(() => _selectedCategoryId = item.categoryId);
                          }
                        },
                        behavior: HitTestBehavior.opaque,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (item.isMore)
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: isDark ? AppColors.darkSurfaceElevated : const Color(0xFFE2EFF1),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Icon(
                                    item.icon,
                                    size: 26,
                                    color: isDark ? AppColors.darkPrimary : AppColors.primary,
                                  ),
                                ),
                              )
                            else
                              AppCategoryIcon(
                                icon: item.icon,
                                color: item.color,
                                size: 52,
                                iconSize: 26,
                                isSelected: isSelected,
                              ),
                            const SizedBox(height: 6),
                            SizedBox(
                              height: 32,
                              child: Text(
                                item.label,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                  color: isSelected
                                      ? brandTeal
                                      : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                                  height: 1.15,
                                ),
                                maxLines: 2,
                                softWrap: true,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                ],

                // 5. Date Shortcuts Section ([MM/dd today], [MM/dd yesterday], [MM/dd previous], [Calendar])
                _buildDateShortcuts(isDark),

                const SizedBox(height: 24),

                // 6. Comment Section (Integrated warm neutral surface)
                AppTextField(
                  controller: _descriptionController,
                  focusNode: _noteFocusNode,
                  label: 'Comment',
                  hintText: 'Add a note...',
                  maxLines: 2,
                  minLines: 1,
                ),
                if (_noteSuggestion != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      onTap: () => _applyNoteSuggestion(_noteSuggestion!),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: (isDark ? AppColors.darkPrimary : AppColors.primary)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: (isDark ? AppColors.darkPrimary : AppColors.primary)
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.lightbulb_outline_rounded,
                              size: 15,
                              color: isDark ? AppColors.darkPrimary : AppColors.primary,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                _noteSuggestion!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? AppColors.darkPrimary : AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 24),

                // 7. Photo Attachments Section
                _buildPhotoSection(isDark),

                if (_isEditing && _createdAt != null) ...[
                  const SizedBox(height: 20),
                  Text(
                    'Created on ${DateFormatter.formatDateAndTime(_createdAt!.toLocal())}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                    ),
                  ),
                ],

                if (_isEditing && _auditLogsFuture != null) ...[
                  const SizedBox(height: 14),
                  _buildAuditHistorySection(
                    isDark: isDark,
                    settings: settings,
                    categoryProvider: categoryProvider,
                  ),
                ],

                const SizedBox(height: 16),
              ],
            ),
          ),

          // 8. Bottom Add Button (Warm yellow wide pill button)
          AppBottomButton(
            label: _isEditing ? 'Save' : 'Add',
            onPressed: _save,
            isLoading: _isSaving,
          ),
        ],
      ),
    ),
  );
}

  Widget _buildDateShortcuts(bool isDark) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final previousDay = today.subtract(const Duration(days: 2));

    final selDay = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    final isTodaySelected = selDay == today;
    final isYesterdaySelected = selDay == yesterday;
    final isPreviousSelected = selDay == previousDay;
    final isCalendarSelected = !isTodaySelected && !isYesterdaySelected && !isPreviousSelected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'DATE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
              ),
            ),
            InkWell(
              onTap: _openDatePicker,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.event_note_rounded,
                      size: 15,
                      color: isDark ? AppColors.darkPrimary : AppColors.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      DateFormat('EEE, d MMM yyyy').format(_selectedDate),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: isDark ? AppColors.darkPrimary : AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _buildDateTile(
                dateText: DateFormat('MM/dd').format(today),
                label: 'today',
                isSelected: isTodaySelected,
                onTap: () => setState(() => _selectedDate = today),
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildDateTile(
                dateText: DateFormat('MM/dd').format(yesterday),
                label: 'yesterday',
                isSelected: isYesterdaySelected,
                onTap: () => setState(() => _selectedDate = yesterday),
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildDateTile(
                dateText: DateFormat('MM/dd').format(previousDay),
                label: 'previous',
                isSelected: isPreviousSelected,
                onTap: () => setState(() => _selectedDate = previousDay),
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: _openDatePicker,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: isCalendarSelected
                      ? (isDark ? AppColors.darkPrimary : AppColors.primary)
                      : (isDark ? AppColors.darkSurfaceElevated : const Color(0xFFEFEFEA)),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isCalendarSelected
                        ? (isDark ? AppColors.darkPrimary : AppColors.primary)
                        : (isDark ? AppColors.darkBorder : const Color(0xFFE5E4DE)),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 18,
                      color: isCalendarSelected
                          ? Colors.white
                          : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
                    ),
                    if (isCalendarSelected) ...[
                      const SizedBox(width: 6),
                      Text(
                        DateFormat('MM/dd').format(_selectedDate),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDateTile({
    required String dateText,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    final activeBg = isDark ? AppColors.darkPrimary : AppColors.primary;
    final inactiveBg = isDark ? AppColors.darkSurfaceElevated : const Color(0xFFEFEFEA);
    final borderColor = isSelected
        ? activeBg
        : (isDark ? AppColors.darkBorder : const Color(0xFFE5E4DE));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? activeBg : inactiveBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              dateText,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isSelected
                    ? Colors.white
                    : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
                height: 1.1,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.9)
                    : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoSection(bool isDark) {
    final tileBg = isDark ? const Color(0xFF1B3B38) : const Color(0xFFE2EFEF);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Photo (${_receiptPaths.length}/3)',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: List.generate(3, (index) {
            final hasPhoto = index < _receiptPaths.length;
            final isNextAvailable = index == _receiptPaths.length;

            return Padding(
              padding: EdgeInsets.only(right: index < 2 ? 12.0 : 0.0),
              child: hasPhoto
                  ? _buildPhotoThumbnail(index, _receiptPaths[index], tileBg, isDark)
                  : _buildAddPhotoSlot(tileBg, isDark, enabled: isNextAvailable),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildPhotoThumbnail(int index, String path, Color tileBg, bool isDark) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: () => PhotoPreviewDialog.show(context, imagePath: path),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: tileBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: FutureBuilder<File?>(
                future: AttachmentService.resolveFile(path),
                builder: (context, snapshot) {
                  final file = snapshot.data;
                  if (file != null && file.existsSync()) {
                    return Image.file(file, fit: BoxFit.cover);
                  }
                  return const Icon(Icons.image_rounded, size: 28, color: AppColors.primary);
                },
              ),
            ),
          ),
        ),
        Positioned(
          top: -4,
          right: -4,
          child: GestureDetector(
            onTap: () {
              setState(() {
                _receiptPaths.removeAt(index);
              });
            },
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: AppColors.expense,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: const Icon(Icons.close_rounded, size: 12, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAddPhotoSlot(Color tileBg, bool isDark, {required bool enabled}) {
    return InkWell(
      onTap: enabled ? () => _showImagePickerOptions(context) : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: enabled ? tileBg : tileBg.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: (isDark ? AppColors.darkBorder : const Color(0xFFD0DFDF)).withValues(alpha: enabled ? 1.0 : 0.4),
            style: BorderStyle.solid,
          ),
        ),
        child: Center(
          child: Icon(
            Icons.add_rounded,
            size: 30,
            color: (isDark ? AppColors.darkPrimary : AppColors.primary).withValues(alpha: enabled ? 1.0 : 0.25),
          ),
        ),
      ),
    );
  }

  Widget _buildAuditHistorySection({
    required bool isDark,
    required SettingsProvider settings,
    required CategoryProvider categoryProvider,
  }) {
    final categoryTypesById = {
      for (final c in categoryProvider.categories) c.id: c.type,
    };
    return FutureBuilder<List<TransactionAuditLog>>(
      future: _auditLogsFuture,
      builder: (context, snapshot) {
        final logs = snapshot.data ?? const <TransactionAuditLog>[];
        final entries = AuditHistoryFormatter.buildEntries(
          logs: logs,
          createdAt: _createdAt ?? DateTime.now(),
          updatedAt: widget.transaction?.updatedAt ?? widget.initialTransaction?.updatedAt,
          currency: settings.currency,
          categoryTypesById: categoryTypesById,
        );
        if (entries.isEmpty) return const SizedBox.shrink();

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.surfaceCard(isDark),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border(isDark)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Activity',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary(isDark),
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < entries.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entries[i].title,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary(isDark),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            entries[i].subtitle,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.lightTextSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  List<_TransactionCategoryItem> _buildWireframeCategories(List<Category> rankedCategories) {
    final result = <_TransactionCategoryItem>[];
    final visibleCats = rankedCategories.take(6).toList();

    // Ensure a selected category (e.g. from More or editing older tx) stays visible
    if (_selectedCategoryId != null) {
      final isAlreadyPresent = visibleCats.any((c) => c.id == _selectedCategoryId);
      if (!isAlreadyPresent) {
        final selCat = rankedCategories.where((c) => c.id == _selectedCategoryId).firstOrNull;
        if (selCat != null) {
          if (visibleCats.length >= 6) {
            visibleCats[visibleCats.length - 1] = selCat;
          } else {
            visibleCats.add(selCat);
          }
        }
      }
    }

    for (final cat in visibleCats) {
      result.add(_TransactionCategoryItem(
        label: cat.name,
        icon: cat.iconData,
        color: cat.color != null ? Color(cat.color!) : const Color(0xFF475569),
        categoryId: cat.id,
      ));
    }

    // 7. Transfers
    result.add(const _TransactionCategoryItem(
      label: 'Transfers',
      icon: Icons.swap_horiz_rounded,
      color: AppColors.transfer,
      isTransfer: true,
    ));

    // 8. More
    result.add(const _TransactionCategoryItem(
      label: 'More',
      icon: Icons.more_horiz_rounded,
      isMore: true,
    ));

    return result;
  }
}

class _TransactionCategoryItem {
  final String label;
  final IconData icon;
  final Color? color;
  final String? categoryId;
  final bool isTransfer;
  final bool isMore;

  const _TransactionCategoryItem({
    required this.label,
    required this.icon,
    this.color,
    this.categoryId,
    this.isTransfer = false,
    this.isMore = false,
  });
}
