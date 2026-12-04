import 'package:flutter/material.dart';
import '../models/clinical_notification.dart';
import '../models/patient.dart';
import '../theme/app_theme.dart';
import '../widgets/account_menu.dart';
import '../widgets/clinic_dialogs.dart';
import '../widgets/add_event_modal.dart';
import '../widgets/sync_status_indicator.dart';
import '../services/examination_preferences_store.dart';
import '../services/offline_sync_service.dart';
import '../services/team_service.dart';
import '../services/workspace_store.dart';
import 'calendar_page_view.dart';
import 'dashboard_screen.dart';
import 'eye_exam_view.dart';
import 'notification_center_view.dart';
import 'patient_profile_view.dart';
import 'patients_screen.dart';
import 'prescription_view.dart';
import 'profile_view.dart';
import 'teams_view.dart';
import 'settings_view.dart';

class MainLayout extends StatefulWidget {
  final VoidCallback onLogout;

  const MainLayout({super.key, required this.onLogout});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  int _selectedIndex = 0;
  int _mobileTabIndex = 0; // 0: Calendar, 1: Agenda, 2: Alerts, 3: Records/Menu
  Patient? _selectedPatient;
  bool _isExamMode = false;
  bool? _userSidebarCollapsed;

  bool _getIsSidebarCollapsed(double width) {
    return _userSidebarCollapsed ?? (width < 1024);
  }

  void _toggleSidebar(double width) {
    setState(() {
      _userSidebarCollapsed = !_getIsSidebarCollapsed(width);
    });
  }
  DateTime? _calendarStartDate; // day picked on the dashboard calendar, if any
  final _searchController = TextEditingController();
  String? _activeTeamId;

  @override
  void initState() {
    super.initState();
    _activeTeamId = TeamService.instance.activeTeam?.id;
    TeamService.instance.addListener(_onTeamServiceChanged);
    PatientRepository.changeNotifier.addListener(_onPatientRepoChanged);
    ThemeController.instance.addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    TeamService.instance.removeListener(_onTeamServiceChanged);
    PatientRepository.changeNotifier.removeListener(_onPatientRepoChanged);
    ThemeController.instance.removeListener(_onThemeChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  void _onTeamServiceChanged() {
    final newTeamId = TeamService.instance.activeTeam?.id;
    if (_activeTeamId != newTeamId) {
      final wasNull = _activeTeamId == null;
      _activeTeamId = newTeamId;
      if (!wasNull) {
        _handleTeamWorkspaceSwitch();
      }
    } else if (!_isIndexPermitted(_selectedIndex)) {
      setState(() {
        _selectedIndex = 0;
        _selectedPatient = null;
        _isExamMode = false;
      });
    }
  }

  void _onPatientRepoChanged() {
    if (!mounted) return;
    if (_selectedPatient != null && !_isPatientValidForActiveTeam(_selectedPatient)) {
      _handleTeamWorkspaceSwitch();
      return;
    }
    setState(() {});
  }

  bool _isIndexPermitted(int index) {
    final isAssistant = TeamService.instance.isAssistant;
    if (isAssistant) {
      if (index == 3 || index == 4 || index == 7) {
        return false;
      }
    }
    if (index == 3 || index == 4) {
      return TeamService.instance.canSeeVisits;
    }
    if (index == 7) {
      return TeamService.instance.canManageMembers;
    }
    return true;
  }

  void _showAccessDeniedNotice([int? targetIndex]) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Color(0xFFD97706).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.shield_outlined, color: Color(0xFFD97706), size: 24),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Access Restricted',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
              ),
            ),
          ],
        ),
        content: Text(
          'Your account is assigned the Assistant role, which is restricted to patient registration and directory management.\n\nClinical examinations, prescription generation, and team settings are reserved for attending physicians and clinic owners.',
          style: TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.45),
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() => _selectedIndex = 0);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('Return to Dashboard'),
          ),
        ],
      ),
    );
  }

  void _setSelectedIndex(int index, {bool isDrawer = false}) {
    if (!_isIndexPermitted(index)) {
      _showAccessDeniedNotice(index);
      return;
    }
    setState(() {
      _selectedIndex = index;
    });
    if (isDrawer && mounted) {
      Navigator.pop(context);
    }
  }

  void _handleTeamWorkspaceSwitch() {
    if (!mounted) return;
    setState(() {
      _selectedPatient = null;
      _isExamMode = false;
      if (!_isIndexPermitted(_selectedIndex) || _selectedIndex == 2 || _selectedIndex == 3 || _selectedIndex == 4) {
        _selectedIndex = 0; // Dashboard of the new active workspace
      }
      _mobileTabIndex = 0;
    });
  }

  bool _isPatientValidForActiveTeam(Patient? patient) {
    if (patient == null) return false;
    if (TeamService.instance.isMasterAdmin) return true;
    final activeTeamId = TeamService.instance.activeTeam?.id;
    if (activeTeamId != null && activeTeamId.isNotEmpty) {
      if (patient.teamId.isNotEmpty && patient.teamId != activeTeamId) {
        return false;
      }
    }
    final inRepo = PatientRepository.getPatientById(patient.id);
    if (inRepo != null) return true;
    return patient.id.isNotEmpty && (patient.teamId.isEmpty || patient.teamId == activeTeamId);
  }

  int _patientProfileInitialTab = 0;

  void _navigateToPatientProfile(Patient patient) {
    final defaultView = ExaminationPreferencesStore.instance.defaultPatientView;
    final canWriteVisits = TeamService.instance.canWriteVisits && !TeamService.instance.isAssistant;
    final canSeeVisits = TeamService.instance.canSeeVisits && !TeamService.instance.isAssistant;
    final isMobile = MediaQuery.of(context).size.width < 600;

    switch (defaultView) {
      case ExaminationPreferencesStore.viewNewExam:
      case 'Clinical Examination':
        if (canWriteVisits && !isMobile) {
          _startExamForPatient(patient, isMobileScreen: false);
        } else {
          // Safely route assistant accounts or mobile viewports to permitted Patient EHR Profile
          setState(() {
            _selectedPatient = patient;
            _patientProfileInitialTab = 0;
            _isExamMode = false;
            _selectedIndex = 2; // Desktop Patients/Records tab
            _mobileTabIndex = 3; // Mobile Records tab
          });
        }
        break;
      case ExaminationPreferencesStore.viewPrescriptions:
        if (canWriteVisits && !isMobile) {
          _openPrescriptionForPatient(patient, isMobileScreen: false);
        } else {
          // Safely route assistant accounts or mobile viewports to permitted Patient EHR Profile
          setState(() {
            _selectedPatient = patient;
            _patientProfileInitialTab = 0;
            _isExamMode = false;
            _selectedIndex = 2; // Desktop Patients/Records tab
            _mobileTabIndex = 3; // Mobile Records tab
          });
        }
        break;
      case ExaminationPreferencesStore.viewEncountersTimeline:
        setState(() {
          _selectedPatient = patient;
          _patientProfileInitialTab = canSeeVisits ? 1 : 0;
          _isExamMode = false;
          _selectedIndex = 2; // Desktop Patients/Records tab
          _mobileTabIndex = 3; // Mobile Records tab
        });
        break;
      case ExaminationPreferencesStore.viewEhrProfile:
      default:
        setState(() {
          _selectedPatient = patient;
          _patientProfileInitialTab = 0;
          _isExamMode = false;
          _selectedIndex = 2; // Desktop Patients/Records tab
          _mobileTabIndex = 3; // Mobile Records tab
        });
        break;
    }
  }

  Future<void> _startExamForPatient(Patient? patient, {bool isMobileScreen = false}) async {
    if (TeamService.instance.isAssistant || !TeamService.instance.canWriteVisits) {
      _showAccessDeniedNotice(3);
      return;
    }
    if (isMobileScreen) {
      _showMobileExamNotice();
      return;
    }
    // An exam with no patient chosen starts a new record, which needs a clinic to go in.
    if (patient == null && !await ensureClinic(context)) return;
    if (!mounted) return;
    setState(() {
      _selectedPatient = patient;
      _isExamMode = true;
      _selectedIndex = 3; // Desktop Examinations tab
    });
  }

  void _openPrescriptionForPatient(Patient patient, {bool isMobileScreen = false}) {
    if (TeamService.instance.isAssistant || !TeamService.instance.canWriteVisits) {
      _showAccessDeniedNotice(4);
      return;
    }
    if (isMobileScreen) {
      _showMobileExamNotice(title: 'Prescription Generator Disabled on Mobile');
      return;
    }
    setState(() {
      _selectedPatient = patient;
      _isExamMode = false;
      _selectedIndex = 4; // Desktop Prescriptions tab
    });
  }

  void _showMobileExamNotice({String title = 'Clinical Exam Disabled on Mobile'}) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Color(0xFFD97706).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.important_devices_rounded, color: Color(0xFFD97706), size: 22),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'Comprehensive ocular drawing and clinical examination modules are optimized for tablet and desktop workstations.\n\nMobile view focuses on Calendar scheduling, Agenda queue management, and Clinical Notifications.',
          style: TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.4),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('Understand'),
          ),
        ],
      ),
    );
  }


  void _showMobileSearchDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Search Patient Record', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: _searchController,
          autofocus: true,
          onSubmitted: (query) {
            if (query.trim().isNotEmpty) {
              final results = PatientRepository.searchPatients(query);
              if (results.isNotEmpty) {
                Navigator.pop(context);
                _navigateToPatientProfile(results.first);
              }
            }
          },
          decoration: InputDecoration(
            hintText: 'Enter patient name or phone...',
            prefixIcon: Icon(Icons.search, color: AppTheme.primaryBlue),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final query = _searchController.text.trim();
              if (query.isNotEmpty) {
                final results = PatientRepository.searchPatients(query);
                if (results.isNotEmpty) {
                  Navigator.pop(context);
                  _navigateToPatientProfile(results.first);
                }
              }
            },
            child: Text('Search'),
          ),
        ],
      ),
    );
  }

  void _showNotificationCenterModal(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 600;
    if (isMobile) {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Container(
          height: MediaQuery.of(ctx).size.height * 0.85,
          decoration: BoxDecoration(
            color: AppTheme.cardBg,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            child: NotificationCenterView(
              onClose: () => Navigator.of(ctx).pop(),
            ),
          ),
        ),
      );
    } else {
      showDialog(
        context: context,
        builder: (ctx) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          backgroundColor: AppTheme.cardBg,
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 680, maxHeight: 720),
            child: NotificationCenterView(
              onClose: () => Navigator.of(ctx).pop(),
            ),
          ),
        ),
      );
    }
  }

  Widget _buildDesktopBody() {
    if (!_isIndexPermitted(_selectedIndex)) {
      return Center(
        child: Container(
          constraints: BoxConstraints(maxWidth: 480),
          margin: EdgeInsets.all(24),
          padding: EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: AppTheme.cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.borderColor),
            boxShadow: [
              BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, 4)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Color(0xFFD97706).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.lock_outline_rounded, color: Color(0xFFD97706), size: 36),
              ),
              SizedBox(height: 16),
              Text(
                'Module Restricted for Assistants',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 10),
              Text(
                'Clinical examination logs, prescriptions, and team management are accessible only by physicians and clinic administrators according to the role permissions matrix.',
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.4),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () => setState(() => _selectedIndex = 0),
                icon: Icon(Icons.dashboard_outlined, size: 18),
                label: Text('Return to Dashboard'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_isExamMode && _selectedPatient != null && _selectedIndex == 3) {
      return EyeExamView(
        key: ValueKey('eye_exam_${_selectedPatient!.id}'),
        patient: _selectedPatient,
        onExamComplete: (completedPatient) {
          setState(() {
            _selectedPatient = completedPatient;
            _isExamMode = false;
            _selectedIndex = 2;
          });
        },
        onOpenPrescription: (p) => _openPrescriptionForPatient(p, isMobileScreen: false),
      );
    }

    switch (_selectedIndex) {
      case 0:
        return DashboardScreen(
          onSelectPatient: _navigateToPatientProfile,
          onStartExam: (p) => _startExamForPatient(p, isMobileScreen: false),
          onOpenPrescription: (p) => _openPrescriptionForPatient(p, isMobileScreen: false),
          onOpenCalendar: (date) => setState(() {
            _calendarStartDate = date;
            _selectedIndex = 1;
          }),
        );
      case 1:
        // The page reads this only when it opens, so it is used up right away and
        // reaching the calendar from the sidebar later starts on today again.
        final startDate = _calendarStartDate;
        _calendarStartDate = null;
        return CalendarPageView(
          onSelectPatient: _navigateToPatientProfile,
          initialDate: startDate,
        );
      case 2:
        if (_selectedPatient != null) {
          if (_isPatientValidForActiveTeam(_selectedPatient)) {
            return PatientProfileView(
              key: ValueKey('patient_profile_${_selectedPatient!.id}_$_patientProfileInitialTab'),
              patientId: _selectedPatient!.id,
              patient: _selectedPatient,
              initialTabIndex: _patientProfileInitialTab,
              onBack: () => setState(() => _selectedPatient = null),
              onStartNewExam: () => _startExamForPatient(_selectedPatient, isMobileScreen: false),
            );
          } else {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _selectedPatient = null);
            });
          }
        }
        return PatientsScreen(
          onSelectPatient: _navigateToPatientProfile,
          onStartExam: (p) => _startExamForPatient(p, isMobileScreen: false),
          onOpenPrescription: (p) => _openPrescriptionForPatient(p, isMobileScreen: false),
        );
      case 3:
        final validPatient = _isPatientValidForActiveTeam(_selectedPatient) ? _selectedPatient : null;
        return EyeExamView(
          key: ValueKey('eye_exam_${validPatient?.id ?? "new"}'),
          patient: validPatient,
          onExamComplete: (completedPatient) {
            setState(() {
              _selectedPatient = completedPatient;
              _isExamMode = false;
              _selectedIndex = 2;
            });
          },
          onOpenPrescription: (p) => _openPrescriptionForPatient(p, isMobileScreen: false),
        );
      case 4:
        final validPatient = _isPatientValidForActiveTeam(_selectedPatient) ? _selectedPatient : null;
        return PrescriptionView(
          key: ValueKey('prescription_${validPatient?.id ?? "none"}'),
          initialPatient: validPatient,
        );
      case 5:
        return SettingsView();
      case 6:
        return ProfileView();
      case 7:
        return TeamsView();
      default:
        return DashboardScreen(
          onSelectPatient: _navigateToPatientProfile,
          onStartExam: (p) => _startExamForPatient(p, isMobileScreen: false),
        );
    }
  }

  Widget _buildMobileBody() {
    switch (_mobileTabIndex) {
      case 0:
        return CalendarPageView(
          onSelectPatient: _navigateToPatientProfile,
        );
      case 1:
        return _buildMobileAgendaTab();
      case 2:
        return NotificationCenterView(
          onClose: () => setState(() => _mobileTabIndex = 0),
        );
      case 3:
      default:
        if (_selectedPatient != null) {
          return PatientProfileView(
            key: ValueKey('mobile_patient_profile_${_selectedPatient!.id}_$_patientProfileInitialTab'),
            patientId: _selectedPatient!.id,
            patient: _selectedPatient,
            initialTabIndex: _patientProfileInitialTab,
            onBack: () => setState(() => _selectedPatient = null),
            onStartNewExam: () => _showMobileExamNotice(),
          );
        }
        return PatientsScreen(
          onSelectPatient: _navigateToPatientProfile,
          onStartExam: (p) => _showMobileExamNotice(),
          onOpenPrescription: (p) => _showMobileExamNotice(title: 'Prescriptions Disabled on Mobile'),
        );
    }
  }



  Widget _buildMobileAgendaTab() {
    final queue = PatientRepository.getTodayQueue();

    return SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Today's Clinic Agenda",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Color(0xFF10B981).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${queue.length} Consultations',
                  style: TextStyle(color: Color(0xFF059669), fontWeight: FontWeight.bold, fontSize: 11),
                ),
              ),
            ],
          ),
          SizedBox(height: 14),

          if (queue.isEmpty)
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppTheme.cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.borderColor),
              ),
              child: Column(
                children: [
                  Icon(Icons.event_available_rounded, size: 36, color: AppTheme.textSecondary),
                  SizedBox(height: 8),
                  Text(
                    'No consultations scheduled for today',
                    style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: NeverScrollableScrollPhysics(),
              itemCount: queue.length,
              separatorBuilder: (context, index) => SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final item = queue[idx];
                return Container(
                  padding: EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.borderColor),
                    boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
                  ),
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryBlue.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.time,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                          ),
                        ),
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.lightBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.visitType,
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 10),
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.1),
                          child: Text(
                            item.patient.fullName.isNotEmpty ? item.patient.fullName[0].toUpperCase() : 'P',
                            style: TextStyle(color: AppTheme.primaryBlue, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.patient.fullName,
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                              ),
                              Text(
                                '${item.patient.mrn} • ${item.patient.gender}, ${item.patient.age} yrs',
                                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Divider(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Calling ${item.patient.phone}...')),
                              );
                            },
                            icon: Icon(Icons.phone, size: 14),
                            label: Text('Call Patient', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.symmetric(vertical: 6),
                            ),
                          ),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => _navigateToPatientProfile(item.patient),
                            icon: Icon(Icons.folder_shared, size: 14),
                            label: Text('View Record', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryBlue,
                              foregroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.symmetric(vertical: 6),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }



  Future<bool> _confirmUnsyncedExit() async {
    final sync = OfflineSyncService();
    final unsynced = sync.pendingCount + sync.failedMutations.length;
    if (unsynced == 0) return true;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706), size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Unsaved Records Pending Sync',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You have $unsynced patient record or mutation(s) pending synchronization with the cloud.',
              style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.textPrimary),
            ),
            const SizedBox(height: 10),
            Text(
              'Navigating away, switching sessions, or logging out now may prevent these uncommitted offline changes from being saved to the clinic database.',
              style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Stay on Page'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Leave Anyway'),
          ),
        ],
      ),
    );

    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: OfflineSyncService().pendingCount == 0 && OfflineSyncService().failedMutations.isEmpty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final canLeave = await _confirmUnsyncedExit();
        if (canLeave && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;

        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          appBar: isMobile
              ? AppBar(
                  backgroundColor: Theme.of(context).cardColor,
                  elevation: 0.5,
                  centerTitle: false,
                  title: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.remove_red_eye, color: AppTheme.primaryBlue, size: 20),
                        SizedBox(width: 6),
                        Text(
                          'DOCRS',
                          style: TextStyle(color: AppTheme.primaryBlue, fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Center(
                        child: SyncStatusIndicator(
                          key: const Key('header-sync-status-indicator'),
                          compact: true,
                          iconOnly: true,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.add_circle_outline_rounded, color: AppTheme.primaryBlue),
                      tooltip: 'Add Event',
                      onPressed: () async {
                        if (await ensureClinic(context) && context.mounted) AddEventModal.show(context);
                      },
                    ),
                    IconButton(
                      icon: Icon(Icons.search, color: AppTheme.textPrimary),
                      tooltip: 'Search Patient',
                      onPressed: () => _showMobileSearchDialog(context),
                    ),
                  ],
                )
              : null,
          body: isMobile
              ? _buildMobileBody()
              : Builder(
                  builder: (context) {
                    final isSidebarCollapsed = _getIsSidebarCollapsed(constraints.maxWidth);
                    return Stack(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AnimatedContainer(
                              duration: Duration(milliseconds: 250),
                              curve: Curves.easeInOut,
                              height: constraints.maxHeight,
                              width: isSidebarCollapsed ? 72 : 240,
                              decoration: BoxDecoration(
                                color: Theme.of(context).cardColor,
                                border: Border(right: BorderSide(color: Theme.of(context).dividerColor)),
                              ),
                              // While the width animates, keep the expanded layout at its full 240px and
                              // let the shrinking box clip it. Squeezing it into the in-between widths
                              // wrapped the labels ("Notificatio ns"). The icon-only layout is used only
                              // once the sidebar has actually reached its collapsed width.
                              child: LayoutBuilder(
                                builder: (context, sidebar) {
                                  if (isSidebarCollapsed && sidebar.maxWidth <= 72.5) {
                                    return _buildSidebarContent(constraints.maxWidth, isDrawer: false, collapsed: true);
                                  }
                                  return ClipRect(
                                    child: OverflowBox(
                                      alignment: Alignment.centerLeft,
                                      minWidth: 240,
                                      maxWidth: 240,
                                      child: _buildSidebarContent(constraints.maxWidth, isDrawer: false),
                                    ),
                                  );
                                },
                              ),
                            ),
                            Expanded(
                              child: SizedBox(
                                height: constraints.maxHeight,
                                child: _buildDesktopBody(),
                              ),
                            ),
                          ],
                        ),
                        AnimatedPositioned(
                          duration: Duration(milliseconds: 250),
                          curve: Curves.easeInOut,
                          left: (isSidebarCollapsed ? 72 : 240) - 14,
                          top: (constraints.maxHeight / 2) - 15,
                          child: Material(
                            color: AppTheme.cardBg,
                            elevation: 4,
                            shape: CircleBorder(
                              side: BorderSide(color: AppTheme.borderColor, width: 1.2),
                            ),
                            child: InkWell(
                              customBorder: CircleBorder(),
                              hoverColor: AppTheme.primaryBlue.withValues(alpha: 0.1),
                              splashColor: AppTheme.primaryBlue.withValues(alpha: 0.2),
                              onTap: () => _toggleSidebar(constraints.maxWidth),
                              child: Padding(
                                padding: EdgeInsets.all(6),
                                child: Icon(
                                  isSidebarCollapsed ? Icons.chevron_right : Icons.chevron_left,
                                  color: AppTheme.primaryBlue,
                                  size: 16,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
          bottomNavigationBar: isMobile
              ? ListenableBuilder(
                  listenable: ClinicalNotificationRepository(),
                  builder: (context, child) {
                    final unread = ClinicalNotificationRepository().unreadCount;

                    return BottomNavigationBar(
                      currentIndex: _mobileTabIndex,
                      onTap: (index) => setState(() => _mobileTabIndex = index),
                      type: BottomNavigationBarType.fixed,
                      selectedItemColor: AppTheme.primaryBlue,
                      unselectedItemColor: AppTheme.textSecondary,
                      selectedFontSize: 11,
                      unselectedFontSize: 11,
                      backgroundColor: Colors.white,
                      elevation: 8,
                      items: [
                        BottomNavigationBarItem(
                          icon: Icon(Icons.calendar_month_rounded),
                          activeIcon: Icon(Icons.calendar_month),
                          label: 'Calendar',
                        ),
                        BottomNavigationBarItem(
                          icon: Icon(Icons.view_agenda_outlined),
                          activeIcon: Icon(Icons.view_agenda_rounded),
                          label: 'Agenda',
                        ),
                        BottomNavigationBarItem(
                          icon: Badge(
                            isLabelVisible: unread > 0,
                            label: Text('$unread', style: TextStyle(fontSize: 10)),
                            child: Icon(Icons.notifications_active_outlined),
                          ),
                          activeIcon: Badge(
                            isLabelVisible: unread > 0,
                            label: Text('$unread', style: TextStyle(fontSize: 10)),
                            child: Icon(Icons.notifications_active_rounded),
                          ),
                          label: 'Alerts',
                        ),
                        BottomNavigationBarItem(
                          icon: Icon(Icons.folder_shared_outlined),
                          activeIcon: Icon(Icons.folder_shared_rounded),
                          label: 'Records',
                        ),
                      ],
                    );
                  },
                )
              : null,
        );
      },
      ),
    );
  }

  Widget _buildSidebarContent(double screenWidth, {bool isDrawer = false, bool collapsed = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          // Same height in both layouts (so nothing jumps when they swap); the collapsed rail
          // is 72px wide minus a 1px border, so its logo needs the narrower side padding.
          padding: EdgeInsets.symmetric(horizontal: collapsed ? 12 : 16, vertical: 16),
          child: Row(
            mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              InkWell(
                onTap: collapsed ? () => _toggleSidebar(screenWidth) : null,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.remove_red_eye, color: AppTheme.primaryBlue, size: 24),
                ),
              ),
              if (!collapsed) ...[
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('DOCRS', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: AppTheme.primaryBlue, letterSpacing: 0.5)),
                      Text('Clinical Record System', style: TextStyle(fontSize: 10, color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (!collapsed)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: SyncStatusIndicator(compact: false),
          )
        else
          Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Center(child: SyncStatusIndicator(compact: true, iconOnly: true)),
          ),
        SizedBox(height: 6),
        Divider(height: 1, color: AppTheme.borderColor),
        Expanded(
          child: _ScrollEdgeShadow(
            builder: (controller) => SingleChildScrollView(
            controller: controller,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: 12),
                _buildNavItem(0, Icons.dashboard_outlined, Icons.dashboard, 'Dashboard', isDrawer: isDrawer, collapsed: collapsed),
                _buildNavItem(1, Icons.calendar_month_outlined, Icons.calendar_month, 'Calendar', isDrawer: isDrawer, collapsed: collapsed),
                SizedBox(height: 14),
                if (!collapsed)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(
                      children: [
                        Icon(Icons.people_alt_outlined, size: 14, color: AppTheme.primaryBlue),
                        SizedBox(width: 6),
                        Text(
                          'PATIENTS',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.1, color: AppTheme.primaryBlue),
                        ),
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Divider(height: 1, color: AppTheme.borderColor),
                  ),
                _buildNavItem(2, Icons.folder_shared_outlined, Icons.folder_shared, 'Records', isDrawer: isDrawer, collapsed: collapsed),
                if (!TeamService.instance.isAssistant && TeamService.instance.canSeeVisits) ...[
                  _buildNavItem(3, Icons.assignment_outlined, Icons.assignment, 'Examinations', isDrawer: isDrawer, collapsed: collapsed),
                  _buildNavItem(4, Icons.local_pharmacy_outlined, Icons.local_pharmacy, 'Prescriptions', isDrawer: isDrawer, collapsed: collapsed),
                ],
                if (_selectedPatient != null && _isPatientValidForActiveTeam(_selectedPatient) && !collapsed)
                  Container(
                    margin: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryBlue.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.account_circle, size: 16, color: AppTheme.primaryBlue),
                        SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _selectedPatient!.fullName,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${_selectedPatient!.mrn} • ${_selectedPatient!.gender}, ${_selectedPatient!.age}y',
                                style: TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        InkWell(
                          onTap: () => setState(() => _selectedPatient = null),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: EdgeInsets.all(2),
                            child: Icon(Icons.close, size: 14, color: AppTheme.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([ClinicalNotificationRepository(), WorkspaceStore.instance]),
          builder: (context, child) {
            final unread = ClinicalNotificationRepository().unreadCount;

            if (collapsed) {
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Center(
                  child: Tooltip(
                    message: 'Notifications ($unread)',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _showNotificationCenterModal(context),
                      child: Container(
                        padding: EdgeInsets.all(12),
                        child: Badge(
                          isLabelVisible: unread > 0,
                          label: Text('$unread', style: TextStyle(fontSize: 10)),
                          child: Icon(
                            Icons.notifications_active_outlined,
                            color: AppTheme.textSecondary,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            return Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  leading: Badge(
                    isLabelVisible: unread > 0,
                    label: Text('$unread', style: TextStyle(fontSize: 10)),
                    child: Icon(
                      Icons.notifications_active_outlined,
                      color: AppTheme.textSecondary,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    'Notifications',
                    style: TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),
                  onTap: () => _showNotificationCenterModal(context),
                ),
              ),
            );
          },
        ),
        Divider(height: 1, color: AppTheme.borderColor),
        AccountMenuTrigger(
          collapsed: collapsed,
          onOpenProfile: () {
            _setSelectedIndex(6, isDrawer: isDrawer);
          },
          onOpenTeams: () {
            _setSelectedIndex(7, isDrawer: isDrawer);
          },
          onOpenSettings: () {
            _setSelectedIndex(5, isDrawer: isDrawer);
          },
          onLogout: () async {
            final sync = OfflineSyncService();
            final unsynced = sync.pendingCount + sync.failedMutations.length;
            if (unsynced > 0) {
              final canLeave = await _confirmUnsyncedExit();
              if (canLeave) {
                widget.onLogout();
              }
              return;
            }

            final confirmed = await showLogoutConfirmationDialog(context);
            if (confirmed) {
              widget.onLogout();
            }
          },
        ),
      ],
    );
  }

  Widget _buildNavItem(int index, IconData icon, IconData activeIcon, String title, {bool isDrawer = false, bool collapsed = false}) {
    final isSelected = _selectedIndex == index;

    if (collapsed) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: Tooltip(
            message: title,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _setSelectedIndex(index, isDrawer: isDrawer),
              child: Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isSelected ? AppTheme.primaryBlue.withValues(alpha: 0.1) : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isSelected ? activeIcon : icon,
                  color: isSelected ? AppTheme.primaryBlue : AppTheme.textSecondary,
                  size: 22,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          selected: isSelected,
          selectedTileColor: AppTheme.primaryBlue.withValues(alpha: 0.1),
          leading: Icon(
            isSelected ? activeIcon : icon,
            color: isSelected ? AppTheme.primaryBlue : AppTheme.textSecondary,
            size: 20,
          ),
          title: Text(
            title,
            style: TextStyle(
              color: isSelected ? AppTheme.primaryBlue : AppTheme.textPrimary,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              fontSize: 14,
            ),
          ),
          onTap: () => _setSelectedIndex(index, isDrawer: isDrawer),
        ),
      ),
    );
  }
}

/// Wraps a scrollable and draws a soft gray shadow along its bottom edge while more
/// content is hidden below, so items don't look abruptly cut off by whatever sits under it.
class _ScrollEdgeShadow extends StatefulWidget {
  final Widget Function(ScrollController controller) builder;

  const _ScrollEdgeShadow({required this.builder});

  @override
  State<_ScrollEdgeShadow> createState() => _ScrollEdgeShadowState();
}

class _ScrollEdgeShadowState extends State<_ScrollEdgeShadow> {
  final ScrollController _controller = ScrollController();
  bool _moreBelow = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_update);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _update() {
    if (!mounted || !_controller.hasClients) return;
    _setMoreBelow(_controller.position);
  }

  void _setMoreBelow(ScrollMetrics metrics) {
    final moreBelow = metrics.maxScrollExtent - metrics.pixels > 1;
    if (moreBelow != _moreBelow) {
      setState(() => _moreBelow = moreBelow);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Window resizes or the patient card appearing change the overflow without scrolling.
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());

    return Stack(
      children: [
        // Fires when the scrollable's size or content changes (e.g. the sidebar
        // animating open or closed), which scrolling alone does not report.
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            _setMoreBelow(notification.metrics);
            return false;
          },
          child: widget.builder(_controller),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 22,
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration: Duration(milliseconds: 150),
              opacity: _moreBelow ? 1 : 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0),
                      Colors.black.withValues(alpha: 0.12),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
