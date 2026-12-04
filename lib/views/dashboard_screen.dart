import '../widgets/clinic_dialogs.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/calendar_event.dart';
import '../models/patient.dart';
import '../services/clinical_reminder_service.dart';
import '../services/profile_store.dart';
import '../services/team_service.dart';
import '../services/workspace_store.dart';
import '../theme/app_theme.dart';
import '../widgets/clinical_modal_picker.dart';
import '../widgets/follow_up_reminders_widget.dart';
import '../widgets/page_header.dart';
import '../widgets/skeleton_loader.dart';
import 'new_patient_modal.dart';
import 'patient_profile_view.dart';

class DashboardScreen extends StatefulWidget {
  final Function(Patient)? onSelectPatient;
  final Function(Patient?)? onStartExam;
  final Function(Patient)? onOpenPrescription;
  /// Opens the calendar page. [date] is the day to select, or null to open it as-is.
  final ValueChanged<DateTime?>? onOpenCalendar;

  const DashboardScreen({
    super.key,
    this.onSelectPatient,
    this.onStartExam,
    this.onOpenPrescription,
    this.onOpenCalendar,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<Patient> _allPatients = [];
  List<Patient> _searchSuggestions = [];
  bool _isSearching = false;
  Timer? _clockTimer;
  String _currentTime = '';
  String _dashboardQueueFilter = 'All';

  void _openFollowUpQueue(ClinicalReminderService service) {
    final targetFilter = service.overdueCount > 0
        ? 'Overdue'
        : (service.dueTodayCount > 0 ? 'Due Today' : (service.dueSoonCount > 0 ? 'Due in 3 Days' : 'All'));

    setState(() {
      _dashboardQueueFilter = targetFilter;
    });

    FollowUpRemindersWidget.showModal(
      context,
      initialFilter: targetFilter,
      onSelectPatient: widget.onSelectPatient,
      onOpenCalendar: widget.onOpenCalendar,
    );
  }

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
    _updateClock();
    PatientRepository.changeNotifier.addListener(_loadDashboardData);
    CalendarEventRepository().addListener(_loadDashboardData);
    TeamService.instance.addListener(_loadDashboardData);
    WorkspaceStore.instance.addListener(_onWorkspaceChanged);
    ClinicalReminderService.instance.addListener(_loadDashboardData);
    _clockTimer = Timer.periodic(Duration(seconds: 1), (_) {
      if (mounted) _updateClock();
    });
  }

  @override
  void dispose() {
    PatientRepository.changeNotifier.removeListener(_loadDashboardData);
    CalendarEventRepository().removeListener(_loadDashboardData);
    TeamService.instance.removeListener(_loadDashboardData);
    WorkspaceStore.instance.removeListener(_onWorkspaceChanged);
    ClinicalReminderService.instance.removeListener(_loadDashboardData);
    _clockTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onWorkspaceChanged() {
    if (!mounted) return;
    setState(() {
      _searchSuggestions = [];
      _isSearching = false;
    });
    _loadDashboardData();
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) {
      return 'Good morning';
    } else if (hour >= 12 && hour < 18) {
      return 'Good afternoon';
    } else {
      return 'Good evening';
    }
  }

  void _updateClock() {
    final now = DateTime.now();
    final hour = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final minute = now.minute.toString().padLeft(2, '0');
    final period = now.hour >= 12 ? 'PM' : 'AM';
    if (mounted) {
      setState(() {
        _currentTime = '$hour:$minute $period';
      });
    }
  }

  void _loadDashboardData() {
    setState(() {
      _allPatients = PatientRepository.getAllPatients();
    });
  }

  void _onSearchChanged(String query) {
    setState(() {
      if (query.trim().isEmpty) {
        _searchSuggestions = [];
        _isSearching = false;
      } else {
        _searchSuggestions = PatientRepository.searchPatients(query);
        _isSearching = true;
      }
    });
  }

  Future<void> _openNewPatientModal() async {
    if (!await ensureClinic(context) || !mounted) return;
    showDialog(
      context: context,
      builder: (dialogCtx) => NewPatientModal(
        onPatientCreated: (newPatient) {
          _loadDashboardData();
          showPatientCreatedSuccessModal(
            context: context,
            patient: newPatient,
            onViewProfile: () {
              if (widget.onSelectPatient != null) {
                widget.onSelectPatient!(newPatient);
              }
            },
            onStartExam: () {
              if (widget.onStartExam != null) {
                widget.onStartExam!(newPatient);
              } else if (widget.onSelectPatient != null) {
                widget.onSelectPatient!(newPatient);
              }
            },
          );
        },
      ),
    );
  }

  void _openPatientSelectorForExam() {
    if (widget.onStartExam != null) {
      widget.onStartExam!(null);
    }
  }

  void _openPatientSelectorForPrescription() {
    _openPatientSelectorModal(
      title: 'Create New Prescription (Rx)',
      subtitle: 'Select patient to generate ophthalmic prescription',
      icon: Icons.medication_rounded,
      color: Color(0xFF0284C7),
      actionLabel: 'Write Rx',
      onSelect: (patient) {
        if (widget.onOpenPrescription != null) {
          widget.onOpenPrescription!(patient);
        } else if (widget.onSelectPatient != null) {
          widget.onSelectPatient!(patient);
        }
      },
    );
  }

  void _openPatientSelectorModal({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required String actionLabel,
    required Function(Patient) onSelect,
  }) {
    showDialog(
      context: context,
      builder: (dialogCtx) {
        String filterText = '';
        return StatefulBuilder(
          builder: (context, setModalState) {
            final allPatients = PatientRepository.getAllPatients();
            final matchingPatients = filterText.isEmpty
                ? allPatients
                : allPatients.where((p) =>
                    p.fullName.toLowerCase().contains(filterText.toLowerCase()) ||
                    p.mrn.toLowerCase().contains(filterText.toLowerCase()) ||
                    p.phone.contains(filterText)
                  ).toList();

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              titlePadding: EdgeInsets.fromLTRB(24, 20, 16, 12),
              contentPadding: EdgeInsets.fromLTRB(24, 0, 24, 20),
              title: Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 22),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                        Text(subtitle, style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      autofocus: true,
                      onChanged: (val) => setModalState(() => filterText = val),
                      decoration: InputDecoration(
                        hintText: 'Search by patient name or phone...',
                        hintStyle: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                        prefixIcon: Icon(Icons.search, size: 20, color: AppTheme.primaryBlue),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppTheme.borderColor),
                        ),
                        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    ),
                    SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: 280),
                      child: matchingPatients.isEmpty
                          ? Padding(
                              padding: EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.person_off_outlined, size: 36, color: AppTheme.textSecondary),
                                  SizedBox(height: 8),
                                  Text('No patients match your search.', style: TextStyle(color: AppTheme.textSecondary)),
                                  SizedBox(height: 12),
                                  TextButton.icon(
                                    onPressed: () {
                                      Navigator.pop(dialogCtx);
                                      _openNewPatientModal();
                                    },
                                    icon: Icon(Icons.person_add, size: 16),
                                    label: Text('Register New Patient', style: TextStyle(fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: matchingPatients.length,
                              separatorBuilder: (_, _) => Divider(height: 1),
                              itemBuilder: (ctx, idx) {
                                final p = matchingPatients[idx];
                                return ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: color.withValues(alpha: 0.1),
                                    child: Text(
                                      p.fullName.isNotEmpty ? p.fullName[0].toUpperCase() : 'P',
                                      style: TextStyle(color: color, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  title: Text(p.fullName, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  subtitle: Text('${p.mrn} â€¢ ${p.gender}, ${p.age} yrs â€¢ ${p.phone}', style: TextStyle(fontSize: 12)),
                                  trailing: ElevatedButton(
                                    onPressed: () {
                                      Navigator.pop(dialogCtx);
                                      onSelect(p);
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: color,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      visualDensity: VisualDensity.compact,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    child: Text(actionLabel, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  ),
                                  onTap: () {
                                    Navigator.pop(dialogCtx);
                                    onSelect(p);
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(dialogCtx);
                    _openNewPatientModal();
                  },
                  icon: Icon(Icons.add, size: 16),
                  label: Text('New Patient'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // =========================================================================
  // TOP "+ NEW" ACTION BUTTON & FLUSH DROPDOWN MENU (CONNECTED SEAMLESSLY)
  // =========================================================================
  Widget _buildNewActionsDropdownButton({double? width}) {
    if (TeamService.instance.isAssistant || !TeamService.instance.canWriteVisits) {
      return InkWell(
        onTap: _openNewPatientModal,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 54,
          width: width,
          padding: EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: AppTheme.primaryBlue,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primaryBlue.withValues(alpha: 0.35),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.person_add_rounded, color: Colors.white, size: 20),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Register Patient',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return InkWell(
      onTap: () {
        showNewRecordActionModal(
          context: context,
          onNewExam: _openPatientSelectorForExam,
          onNewRx: _openPatientSelectorForPrescription,
          onRegisterPatient: _openNewPatientModal,
        );
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 54,
        width: width ?? 260,
        decoration: BoxDecoration(
          color: AppTheme.primaryBlue,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primaryBlue.withValues(alpha: 0.35),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_rounded, color: Colors.white, size: 20),
            SizedBox(width: 8),
            Text(
              'New',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 15,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.all(PageHeader.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Doctor / Assistant Greeting Header
          ListenableBuilder(
            listenable: Listenable.merge([ProfileStore.instance, TeamService.instance]),
            builder: (context, _) {
              final isAssistant = TeamService.instance.isAssistant;
              final rawName = ProfileStore.instance.doctorName.text.trim();
              final defaultName = isAssistant ? 'Clinical Assistant' : 'Dr. Sigrid Robillos, MD';
              final name = rawName.isNotEmpty ? rawName : defaultName;
              return PageHeader(
                title: '$_greeting, $name',
                subtitle: isAssistant
                    ? 'Manage patient records, registrations, and demographic directories.'
                    : 'Manage patient records, review examination history, and create digital prescriptions.',
              );
            },
          ),

          // Automated Reminder & Return Alert Banner
          ListenableBuilder(
            listenable: ClinicalReminderService.instance,
            builder: (context, _) {
              final service = ClinicalReminderService.instance;
              if (service.totalActionableCount == 0) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: _buildReminderAlertBanner(service),
              );
            },
          ),

          // 2. Today's Patient Queue Overview (Left) & Clinical Calendar with Date/Time (Right)
          // Both cards read the calendar's events, so they refresh when one is added or changed.
          ListenableBuilder(
            listenable: Listenable.merge([CalendarEventRepository(), CalendarEventRepository().isLoading, WorkspaceStore.instance]),
            builder: (context, _) => LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 960;
                if (isNarrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildTodayQueueCard(isNarrow: true),
                      SizedBox(height: 16),
                      _buildMiniCalendarCard(isNarrow: true),
                    ],
                  );
                }

                // Wide: the queue card is as tall as the calendar and its list scrolls
                // inside, so a long queue never stretches the calendar.
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _buildTodayQueueCard(isNarrow: false)),
                      SizedBox(width: 20),
                      _buildMiniCalendarCard(isNarrow: false),
                    ],
                  ),
                );
              },
            ),
          ),
          SizedBox(height: 28),

          // 2.5 Automated Follow-Up Reminders & Return Queue
          FollowUpRemindersWidget(
            initialFilter: _dashboardQueueFilter,
            onSelectPatient: widget.onSelectPatient,
            onOpenCalendar: widget.onOpenCalendar,
          ),
          SizedBox(height: 28),

          // 3. Search Bar Box + Dropdown Suggestions (Directly on top of Clinical Patient Records)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final isMobile = constraints.maxWidth < 600;

                  final searchBarContainer = Container(
                    height: 54,
                    decoration: BoxDecoration(
                      color: AppTheme.cardBg,
                      borderRadius: _isSearching && _searchController.text.trim().isNotEmpty
                          ? BorderRadius.only(topLeft: Radius.circular(28), topRight: Radius.circular(28))
                          : BorderRadius.circular(28),
                      border: Border.all(color: AppTheme.borderColor),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black12,
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    padding: EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Icon(Icons.search, color: AppTheme.primaryBlue, size: 22),
                        SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            onChanged: _onSearchChanged,
                            style: TextStyle(color: AppTheme.textPrimary, fontSize: 14),
                            decoration: InputDecoration(
                              hintText: 'Search patient by name or phone...',
                              hintStyle: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                              filled: false,
                              fillColor: Colors.transparent,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                        if (_searchController.text.isNotEmpty)
                          IconButton(
                            icon: Icon(Icons.close, size: 18, color: AppTheme.textSecondary),
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchController.clear();
                              _onSearchChanged('');
                            },
                          ),
                      ],
                    ),
                  );

                  if (isMobile) {
                    return Column(
                      children: [
                        searchBarContainer,
                        SizedBox(height: 12),
                        _buildNewActionsDropdownButton(width: double.infinity),
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: searchBarContainer),
                      SizedBox(width: 14),
                      _buildNewActionsDropdownButton(),
                    ],
                  );
                },
              ),

              // Floating/Flush Dropdown of Patient Names attached below the Search Bar
              if (_isSearching && _searchController.text.trim().isNotEmpty)
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.only(bottomLeft: Radius.circular(20), bottomRight: Radius.circular(20)),
                    border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.3)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 16,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  padding: EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'PATIENTS FOUND (${_searchSuggestions.length})',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.8,
                                color: AppTheme.primaryBlue,
                              ),
                            ),
                            InkWell(
                              onTap: () {
                                _searchController.clear();
                                _onSearchChanged('');
                              },
                              child: Text(
                                'Close',
                                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 8),
                      if (_searchSuggestions.isEmpty)
                        Padding(
                          padding: EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline, size: 16, color: Color(0xFFE11D48)),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'No patient matching "${_searchController.text}" found in database.',
                                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () {
                                  _searchController.clear();
                                  _onSearchChanged('');
                                  _openNewPatientModal();
                                },
                                icon: Icon(Icons.add, size: 14),
                                label: Text('Register New Patient', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                        )
                      else
                        ..._searchSuggestions.map((patient) {
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () {
                                _searchController.clear();
                                _onSearchChanged('');
                                if (widget.onSelectPatient != null) {
                                  widget.onSelectPatient!(patient);
                                }
                              },
                              borderRadius: BorderRadius.circular(8),
                              hoverColor: AppTheme.primaryBlue.withValues(alpha: 0.05),
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 16,
                                      backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.1),
                                      child: Text(
                                        patient.fullName.isNotEmpty ? patient.fullName[0].toUpperCase() : 'P',
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                                      ),
                                    ),
                                    SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            patient.fullName,
                                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                                          ),
                                          SizedBox(height: 2),
                                          Text(
                                            '${patient.mrn} â€¢ ${patient.gender}, ${patient.age} yrs â€¢ ${patient.phone}',
                                            style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryBlue.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.folder_shared_outlined, size: 12, color: AppTheme.primaryBlue),
                                          SizedBox(width: 4),
                                          Text('View Records', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue)),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
            ],
          ),
          SizedBox(height: 24),

          // 4. Patient Records Grid Header (Always visible and intact)
          Text(
            'Clinical Patient Records',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
          ),
          SizedBox(height: 16),

          ValueListenableBuilder<bool>(
            valueListenable: PatientRepository.isLoading,
            builder: (context, isLoading, _) {
              if (isLoading || TeamService.instance.loading) {
                return _buildSkeletonGrid();
              }
              if (_allPatients.isEmpty) {
                return Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      'No patient records in database.',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 14),
                    ),
                  ),
                );
              }
              return _buildPatientGrid();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSkeletonGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossCount = math.max(1, (constraints.maxWidth / 420).floor());
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossCount,
            mainAxisExtent: 220,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
          ),
          itemCount: 6,
          itemBuilder: (context, index) => const SkeletonPatientCard(),
        );
      },
    );
  }

  Widget _buildPatientGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossCount = math.max(1, (constraints.maxWidth / 420).floor());
        return GridView.builder(
          shrinkWrap: true,
          physics: NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossCount,
            mainAxisExtent: 220,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
          ),
          itemCount: _allPatients.length,
          itemBuilder: (context, index) {
            final patient = _allPatients[index];
            final hasDiagnosis = patient.previousDiagnoses.isNotEmpty;

            return Card(
              color: AppTheme.cardBg,
              elevation: 1,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: AppTheme.borderColor),
              ),
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        if (widget.onSelectPatient != null) {
                          widget.onSelectPatient!(patient);
                        } else {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => PatientProfileView(patientId: patient.id),
                            ),
                          );
                        }
                      },
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.1),
                            child: Text(
                              patient.fullName.isNotEmpty ? patient.fullName[0] : 'P',
                              style: TextStyle(color: AppTheme.primaryBlue, fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  patient.fullName,
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.textPrimary),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${patient.mrn} • ${patient.gender}, ${patient.age}y',
                                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryBlue.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${patient.totalVisits} Visits',
                              style: TextStyle(color: AppTheme.primaryBlue, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),

                    SizedBox(height: 6),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.phone_outlined, size: 12, color: AppTheme.textSecondary),
                              SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  patient.phone,
                                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.history_outlined, size: 12, color: AppTheme.textSecondary),
                            SizedBox(width: 4),
                            Text('Last: ${formatClinicalDate(patient.lastVisitDate)}', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                          ],
                        ),
                      ],
                    ),

                    SizedBox(height: 6),

                    Row(
                      children: [
                        Icon(Icons.medical_information_outlined, size: 12, color: Color(0xFFD97706)),
                        SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            hasDiagnosis ? patient.previousDiagnoses.first : 'No prior registered conditions',
                            style: TextStyle(fontSize: 11, color: Color(0xFFD97706), fontWeight: FontWeight.bold),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: 8),

                    Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: OutlinedButton(
                            onPressed: () {
                              if (widget.onSelectPatient != null) {
                                widget.onSelectPatient!(patient);
                              } else {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => PatientProfileView(patientId: patient.id),
                                  ),
                                );
                              }
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.primaryBlue,
                              side: BorderSide(color: AppTheme.borderColor),
                              padding: EdgeInsets.symmetric(vertical: 9),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            child: Text('View History', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          flex: 5,
                          child: _buildPatientCardNewActionsButton(patient),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildPatientCardNewActionsButton(Patient patient) {
    if (TeamService.instance.isAssistant || !TeamService.instance.canWriteVisits) {
      return InkWell(
        onTap: () {
          if (widget.onSelectPatient != null) {
            widget.onSelectPatient!(patient);
          }
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.primaryBlue.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.folder_shared_outlined, color: AppTheme.primaryBlue, size: 14),
              SizedBox(width: 4),
              Flexible(
                child: Text(
                  'View Profile',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppTheme.primaryBlue, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return InkWell(
      onTap: () {
        showClinicalActionModal(
          context: context,
          title: 'Action for ${patient.fullName}',
          subtitle: 'MRN: ${patient.mrn} • ${patient.age} yrs, ${patient.gender}',
          actions: [
            ClinicalActionItem(
              id: 'exam',
              title: 'New Examination',
              subtitle: 'Open consultation paper sheet for ${patient.fullName}',
              icon: Icons.draw_rounded,
              color: AppTheme.primaryBlue,
              onTap: () {
                if (widget.onStartExam != null) {
                  widget.onStartExam!(patient);
                } else if (widget.onSelectPatient != null) {
                  widget.onSelectPatient!(patient);
                }
              },
            ),
            ClinicalActionItem(
              id: 'rx',
              title: 'New Prescription (Rx)',
              subtitle: 'Write digital prescription for ${patient.fullName}',
              icon: Icons.medication_rounded,
              color: Color(0xFF0284C7),
              onTap: () {
                if (widget.onOpenPrescription != null) {
                  widget.onOpenPrescription!(patient);
                } else if (widget.onSelectPatient != null) {
                  widget.onSelectPatient!(patient);
                }
              },
            ),
          ],
        );
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.primaryBlue,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add, color: Colors.white, size: 15),
            SizedBox(width: 4),
            Text(
              'New',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReminderAlertBanner(ClinicalReminderService service) {
    final overdue = service.overdueCount;
    final dueToday = service.dueTodayCount;
    final dueSoon = service.dueSoonCount;

    final hasOverdue = overdue > 0;
    final borderColor = hasOverdue ? const Color(0xFFFCA5A5) : const Color(0xFFFDE68A);
    final bgColor = hasOverdue ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB);
    final textColor = hasOverdue ? const Color(0xFF991B1B) : const Color(0xFF92400E);
    final iconColor = hasOverdue ? const Color(0xFFDC2626) : const Color(0xFFD97706);

    final parts = <String>[];
    if (overdue > 0) parts.add('$overdue overdue follow-up${overdue > 1 ? 's' : ''}');
    if (dueToday > 0) parts.add('$dueToday due today');
    if (dueSoon > 0) parts.add('$dueSoon due in 3 days');

    return Container(
      key: const Key('dashboard_reminder_alert_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(
            hasOverdue ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
            color: iconColor,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Patient Return Alerts: ${parts.join(', ')}.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textColor),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              key: const Key('dashboard_view_follow_up_queue_button'),
              borderRadius: BorderRadius.circular(6),
              onTap: () => _openFollowUpQueue(service),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: iconColor.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'View Queue',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textColor),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.arrow_forward_rounded, size: 12, color: textColor),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // CLINICAL MINI-CALENDAR CARD (TAP TO OPEN THE CALENDAR PAGE)
  // =========================================================================
  Widget _buildMiniCalendarCard({bool isNarrow = false}) {
    final onOpenCalendar = widget.onOpenCalendar;
    final now = DateTime.now();
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final firstWeekday = DateTime(now.year, now.month, 1).weekday % 7; // 0 for Sun

    // Days of this month that have at least one calendar event.
    final daysWithEvents = {
      for (final e in CalendarEventRepository().events)
        if (e.dateTime.year == now.year && e.dateTime.month == now.month) e.dateTime.day,
    };

    const weekdays = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
    // Time and date share one style in the calendar header.
    final headerTextStyle = TextStyle(fontWeight: FontWeight.bold, color: AppTheme.textPrimary, fontSize: 13);

    final weekRows = <Widget>[];
    for (int week = 0; week < 5; week++) {
      final dayCells = <Widget>[];
      for (int day = 0; day < 7; day++) {
        final index = week * 7 + day;
        final dayNumber = index - firstWeekday + 1;
        if (dayNumber < 1 || dayNumber > daysInMonth) {
          dayCells.add(Expanded(child: SizedBox(height: 28)));
        } else {
          final isToday = dayNumber == now.day;
          final hasAppointments = daysWithEvents.contains(dayNumber);
          final date = DateTime(now.year, now.month, dayNumber);

          dayCells.add(
            Expanded(
              child: Center(
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: Material(
                    color: isToday ? AppTheme.primaryBlue : Colors.transparent,
                    shape: CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: Key('dashboard_calendar_day_$dayNumber'),
                      customBorder: CircleBorder(),
                      hoverColor: AppTheme.primaryBlue.withValues(alpha: isToday ? 0.25 : 0.12),
                      onTap: onOpenCalendar == null ? null : () => onOpenCalendar(date),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Text(
                            '$dayNumber',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: isToday ? FontWeight.bold : FontWeight.w500,
                              color: isToday ? Colors.white : AppTheme.textPrimary,
                            ),
                          ),
                          // Blue dot under the number when the day has an event or reminder.
                          if (hasAppointments)
                            Positioned(
                              bottom: 3,
                              child: Container(
                                key: Key('dashboard_calendar_dot'),
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: isToday ? Colors.white : AppTheme.primaryBlue,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
      }
      weekRows.add(
        Padding(
          padding: EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: dayCells,
          ),
        ),
      );
    }

    // Clicking the header opens the calendar as-is; clicking a day opens it on that day.
    final header = Container(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      // No fill of its own: the Material below paints it, so the hover ripple shows.
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppTheme.borderColor)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              formatClinicalDate(now.toString().substring(0, 10)),
              style: headerTextStyle,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: 8),
          Text(
            _currentTime.isNotEmpty ? _currentTime : '11:45 AM',
            style: headerTextStyle,
          ),
        ],
      ),
    );
    const headerShape = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16)));
    final headerButton = Material(
      color: AppTheme.cardBg,
      shape: headerShape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('dashboard_mini_calendar_header'),
        onTap: onOpenCalendar == null ? null : () => onOpenCalendar(null),
        child: header,
      ),
    );

    final card = Container(
      key: Key('dashboard_mini_calendar_body'),
      width: isNarrow ? double.infinity : 360,
      decoration: BoxDecoration(
        color: AppTheme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // STACKED DATE & TIME HEADER (Right on top of the Calendar)
          if (onOpenCalendar == null)
            headerButton
          else
            Tooltip(message: 'Open calendar', child: headerButton),

          // CALENDAR BODY
          Padding(
            padding: EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Weekday headers
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: weekdays.map((w) {
                    final isWeekend = w == 'Su' || w == 'Sa';
                    return Expanded(
                      child: Text(
                        w,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isWeekend ? Color(0xFFEF4444) : AppTheme.textSecondary,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                SizedBox(height: 6),

                // Days grid (5 rows)
                ...weekRows,
              ],
            ),
          ),
        ],
      ),
    );

    return card;
  }

  // =========================================================================
  // TODAY'S PATIENT SCHEDULE / QUEUE CARD
  // =========================================================================
  Widget _buildTodayQueueCard({bool isNarrow = false}) {
    final calRepo = CalendarEventRepository();
    final queue = calRepo.getEventsForDay(DateTime.now());
    final isEventsLoading = calRepo.isLoading.value || TeamService.instance.loading;
    final queueItems = _buildQueueItems(queue);

    Widget emptyContent = isEventsLoading
        ? Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryBlue),
                ),
                SizedBox(width: 8),
                Text(
                  'Loading schedule...',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
              ],
            ),
          )
        : Center(
            child: Text(
              'Nothing scheduled for today',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
          );

    return Container(
      width: isNarrow ? double.infinity : null,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Named "Schedules" (not "Patient Queue") because it will hold more than patient visits.
          Text(
            'Schedules',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textPrimary),
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: 12),
          if (isNarrow)
            if (queue.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: emptyContent,
              )
            else
              ...queueItems
          else
            // The Stack + Positioned.fill contributes no height of its own, so the
            // card takes the calendar's height and the list scrolls within it.
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: queue.isEmpty
                        ? emptyContent
                        : ListView(padding: EdgeInsets.zero, children: queueItems),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildQueueItems(List<CalendarEvent> events) {
    return [
      for (final event in events)
        Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Material(
            color: AppTheme.cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: AppTheme.borderColor),
            ),
            child: InkWell(
              key: Key('schedule_event_${event.id}'),
              borderRadius: BorderRadius.circular(10),
              onTap: widget.onOpenCalendar == null ? null : () => widget.onOpenCalendar!(event.dateTime),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryBlue.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        TimeOfDay.fromDateTime(event.dateTime).format(context),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            event.patientName,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppTheme.textPrimary,
                              decoration: event.isCompleted ? TextDecoration.lineThrough : null,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${event.title} • ${event.location}',
                            style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (event.isCompleted)
                      Icon(Icons.check_circle, size: 16, color: Color(0xFF10B981)),
                  ],
                ),
              ),
            ),
          ),
        ),
    ];
  }
}
