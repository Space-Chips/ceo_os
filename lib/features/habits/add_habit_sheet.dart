import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:provider/provider.dart';

import '../../core/access/paid_feature.dart';
import '../../core/access/paywall_launcher.dart';
import '../../core/access/plan_limit.dart';
import '../../core/providers/habit_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/repositories/feature_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import 'create_goal_sheet.dart';

class AddHabitSheet extends StatefulWidget {
  final Map<String, String>? preset;

  /// Preselects this goal when the sheet opens (e.g. "+ Add habit" from a
  /// goal card).
  final String? initialGoal;

  const AddHabitSheet({super.key, this.preset, this.initialGoal});

  @override
  State<AddHabitSheet> createState() => _AddHabitSheetState();
}

class _AddHabitSheetState extends State<AddHabitSheet> {
  final FeatureRepository _featureRepository = FeatureRepository();
  final TextEditingController _habitNameCtrl = TextEditingController();

  static const Map<String, String> _presetCategoryKeys = {
    'LIFE': 'l16_habit_cat_life',
    'HEALTH': 'l16_habit_cat_health',
    'SPORTS': 'l16_habit_cat_sports',
    'MINDSET': 'l16_habit_cat_mindset',
  };

  static const Map<String, List<Map<String, String>>> _presetCategories = {
    'LIFE': [
      {
        'title': 'l16_habit_daily_check_in',
        'quote': 'l16_habit_daily_check_in_quote',
        'icon': 'check',
      },
      {
        'title': 'l16_habit_learn_musical_instruments',
        'quote': 'l16_habit_learn_musical_instruments_quote',
        'icon': 'music',
      },
      {
        'title': 'l16_habit_listen_to_music',
        'quote': 'l16_habit_listen_to_music_quote',
        'icon': 'headphones',
      },
      {
        'title': 'l16_habit_watch_a_movie',
        'quote': 'l16_habit_watch_a_movie_quote',
        'icon': 'film',
      },
      {
        'title': 'l16_habit_reduce_screen_time',
        'quote': 'l16_habit_reduce_screen_time_quote',
        'icon': 'phone_off',
      },
      {
        'title': 'l16_habit_learn_new_words',
        'quote': 'l16_habit_learn_new_words_quote',
        'icon': 'book',
      },
      {
        'title': 'l16_habit_learn_a_new_language',
        'quote': 'l16_habit_learn_a_new_language_quote',
        'icon': 'globe',
      },
      {
        'title': 'l16_habit_read',
        'quote': 'l16_habit_read_quote',
        'icon': 'book_open',
      },
      {
        'title': 'l16_habit_write',
        'quote': 'l16_habit_write_quote',
        'icon': 'pencil',
      },
      {
        'title': 'l16_habit_keep_a_diary',
        'quote': 'l16_habit_keep_a_diary_quote',
        'icon': 'notebook',
      },
      {
        'title': 'l16_habit_track_expenses',
        'quote': 'l16_habit_track_expenses_quote',
        'icon': 'money',
      },
      {
        'title': 'l16_habit_connect_a_loved_one',
        'quote': 'l16_habit_connect_a_loved_one_quote',
        'icon': 'heart',
      },
      {
        'title': 'l16_habit_no_video_games',
        'quote': 'l16_habit_no_video_games_quote',
        'icon': 'game_controller_off',
      },
      {
        'title': 'l16_habit_help_others',
        'quote': 'l16_habit_help_others_quote',
        'icon': 'hand_heart',
      },
      {
        'title': 'l16_habit_take_photos',
        'quote': 'l16_habit_take_photos_quote',
        'icon': 'camera',
      },
      {
        'title': 'l16_habit_clean_up',
        'quote': 'l16_habit_clean_up_quote',
        'icon': 'broom',
      },
      {
        'title': 'l16_habit_do_housework',
        'quote': 'l16_habit_do_housework_quote',
        'icon': 'home',
      },
      {
        'title': 'l16_habit_water_flowers',
        'quote': 'l16_habit_water_flowers_quote',
        'icon': 'flower',
      },
      {
        'title': 'l16_habit_walk_the_dog',
        'quote': 'l16_habit_walk_the_dog_quote',
        'icon': 'dog',
      },
      {
        'title': 'l16_habit_be_a_good_cat_keeper',
        'quote': 'l16_habit_be_a_good_cat_keeper_quote',
        'icon': 'cat',
      },
      {
        'title': 'l16_habit_watch_a_documentary',
        'quote': 'l16_habit_watch_a_documentary_quote',
        'icon': 'tv',
      },
      {
        'title': 'l16_habit_get_news_updates',
        'quote': 'l16_habit_get_news_updates_quote',
        'icon': 'newspaper',
      },
      {'title': 'l16_habit_watch_tv_shows', 'quote': 'l16_habit_watch_tv_shows_quote', 'icon': 'tv'},
      {
        'title': 'l16_habit_watch_soap_opera',
        'quote': 'l16_habit_watch_soap_opera_quote',
        'icon': 'tv',
      },
    ],
    'HEALTH': [
      {
        'title': 'l16_habit_take_medicine',
        'quote': 'l16_habit_take_medicine_quote',
        'icon': 'pill',
      },
      {
        'title': 'l16_habit_take_care_of_eyes',
        'quote': 'l16_habit_take_care_of_eyes_quote',
        'icon': 'eye',
      },
      {
        'title': 'l16_habit_brush_teeth',
        'quote': 'l16_habit_brush_teeth_quote',
        'icon': 'smile',
      },
      {'title': 'l16_habit_take_a_shower', 'quote': 'l16_habit_take_a_shower_quote', 'icon': 'drop'},
      {
        'title': 'l16_habit_do_skincare',
        'quote': 'l16_habit_do_skincare_quote',
        'icon': 'sparkles',
      },
      {
        'title': 'l16_habit_keep_fit',
        'quote': 'l16_habit_keep_fit_quote',
        'icon': 'fitness',
      },
      {
        'title': 'l16_habit_quit_smoking',
        'quote': 'l16_habit_quit_smoking_quote',
        'icon': 'smoke_off',
      },
      {
        'title': 'l16_habit_quit_alcohol',
        'quote': 'l16_habit_quit_alcohol_quote',
        'icon': 'no_drink',
      },
    ],
    'SPORTS': [
      {'title': 'l16_habit_swim', 'quote': 'l16_habit_swim_quote', 'icon': 'waves'},
      {
        'title': 'l16_habit_exercise',
        'quote': 'l16_habit_exercise_quote',
        'icon': 'dumbell',
      },
      {'title': 'l16_habit_take_a_walk', 'quote': 'l16_habit_take_a_walk_quote', 'icon': 'walk'},
      {
        'title': 'l16_habit_stand',
        'quote': 'l16_habit_stand_quote',
        'icon': 'stand',
      },
      {
        'title': 'l16_habit_do_neck_exercises',
        'quote': 'l16_habit_do_neck_exercises_quote',
        'icon': 'body',
      },
    ],
    'MINDSET': [
      {
        'title': 'l16_habit_complain_less',
        'quote': 'l16_habit_complain_less_quote',
        'icon': 'mouth_off',
      },
      {
        'title': 'l16_habit_self_reflection',
        'quote': 'l16_habit_self_reflection_quote',
        'icon': 'mirror',
      },
      {
        'title': 'l16_habit_plan_your_day',
        'quote': 'l16_habit_plan_your_day_quote',
        'icon': 'calendar',
      },
      {
        'title': 'l16_habit_stay_positive',
        'quote': 'l16_habit_stay_positive_quote',
        'icon': 'sun',
      },
      {
        'title': 'l16_habit_groom_yourself',
        'quote': 'l16_habit_groom_yourself_quote',
        'icon': 'shirt',
      },
      {
        'title': 'l16_habit_no_dirty_words',
        'quote': 'l16_habit_no_dirty_words_quote',
        'icon': 'chat_off',
      },
      {
        'title': 'l16_habit_say_i_love_you',
        'quote': 'l16_habit_say_i_love_you_quote',
        'icon': 'heart_text',
      },
      {
        'title': 'l16_habit_smile_to_yourself',
        'quote': 'l16_habit_smile_to_yourself_quote',
        'icon': 'smile_face',
      },
    ],
  };

  List<String> _goals = const [];
  String? _selectedGoal;
  bool _isDaily = false;
  final List<int> _selectedWeekdays = [];
  bool _saving = false;
  String _selectedIcon = 'check';
  String? _selectedQuote;

  List<_HabitPresetItem> get _presetItems {
    return _presetCategories.entries
        .expand(
          (entry) => entry.value.map(
            (item) => _HabitPresetItem(
              category: _presetCategoryKeys[entry.key] ?? entry.key,
              title: item['title'] ?? '',
              quote: item['quote'] ?? '',
              icon: item['icon'] ?? 'check',
            ),
          ),
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _selectedGoal = widget.initialGoal;
    _loadGoals();
    if (widget.preset != null) {
      _applyPreset(
        _HabitPresetItem(
          category: 'l16_habit_cat_preset',
          title: widget.preset!['title'] ?? '',
          quote: widget.preset!['quote'] ?? '',
          icon: widget.preset!['icon'] ?? 'check',
        ),
      );
    }
  }

  Future<void> _loadGoals() async {
    final objectives = await _featureRepository.getObjectives();
    if (!mounted) return;
    setState(() {
      _goals = objectives
          .map((o) => parseGoalName(o.title))
          .where((t) => t.isNotEmpty)
          .toList();
      if (_selectedGoal != null && !_goals.contains(_selectedGoal)) {
        _selectedGoal = null;
      }
      // With a single goal there is nothing to choose — preselect it so the
      // habit form is never silently invalid.
      if (_selectedGoal == null && _goals.length == 1) {
        _selectedGoal = _goals.first;
      }
    });
  }

  Future<void> _showCreateGoalDialog() async {
    final created = await showCreateGoalSheet(context);
    if (created == null || !mounted) return;
    await _loadGoals();
    if (!mounted) return;
    setState(() => _selectedGoal = created);
  }

  IconData _presetIcon(String iconName) {
    switch (iconName) {
      case 'check':
        return CupertinoIcons.check_mark_circled;
      case 'music':
        return CupertinoIcons.music_note_2;
      case 'headphones':
        return CupertinoIcons.headphones;
      case 'film':
      case 'tv':
        return CupertinoIcons.tv;
      case 'phone_off':
        return CupertinoIcons.phone_down_fill;
      case 'book':
      case 'book_open':
      case 'notebook':
        return CupertinoIcons.book;
      case 'globe':
        return CupertinoIcons.globe;
      case 'pencil':
        return CupertinoIcons.pencil;
      case 'money':
        return CupertinoIcons.money_dollar_circle;
      case 'heart':
      case 'heart_text':
      case 'hand_heart':
        return CupertinoIcons.heart;
      case 'camera':
        return CupertinoIcons.camera;
      case 'home':
        return CupertinoIcons.home;
      case 'flower':
      case 'leaf':
        return CupertinoIcons.leaf_arrow_circlepath;
      case 'dog':
        return CupertinoIcons.paw;
      case 'cat':
        return CupertinoIcons.paw_solid;
      case 'newspaper':
        return CupertinoIcons.news;
      case 'pill':
        return CupertinoIcons.bandage;
      case 'eye':
        return CupertinoIcons.eye;
      case 'drop':
      case 'water':
        return CupertinoIcons.drop;
      case 'fitness':
      case 'dumbell':
        return CupertinoIcons.sportscourt;
      case 'smoke_off':
      case 'no_drink':
      case 'game_controller_off':
        return CupertinoIcons.nosign;
      case 'waves':
        return CupertinoIcons.waveform_path;
      case 'walk':
      case 'stand':
      case 'body':
        return CupertinoIcons.person;
      case 'calendar':
        return CupertinoIcons.calendar;
      case 'sun':
        return CupertinoIcons.sun_max;
      case 'moon':
        return CupertinoIcons.moon;
      case 'sparkles':
      case 'smile_face':
      case 'mirror':
        return CupertinoIcons.sparkles;
      case 'smile':
        return CupertinoIcons.smiley;
      case 'broom':
      case 'shirt':
      case 'mouth_off':
      default:
        return CupertinoIcons.star;
    }
  }

  String _t(String key) => context.read<LanguageProvider>().t(key);

  void _applyPreset(_HabitPresetItem preset) {
    setState(() {
      _habitNameCtrl.text = _t(preset.title);
      _selectedIcon = preset.icon;
      _selectedQuote = _t(preset.quote);
    });
  }

  String? get _missingRequirement {
    if (_habitNameCtrl.text.trim().isEmpty) {
      return _t('l16_enter_a_habit_name');
    }
    if (_selectedGoal == null) {
      return _t('l16_select_a_goal_to_attach_this');
    }
    if (!_isDaily && _selectedWeekdays.isEmpty) {
      return _t('l16_choose_daily_or_pick_at_least');
    }
    return null;
  }

  Future<void> _addHabit() async {
    if (_saving) return;
    final missing = _missingRequirement;
    debugPrint('[HABIT⚑ui] _addHabit tap: missing=$missing goal="$_selectedGoal" '
        'daily=$_isDaily days=$_selectedWeekdays name="${_habitNameCtrl.text.trim()}"');
    if (missing != null) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialogCtx) => CupertinoAlertDialog(
          title: Text(_t('l16_almost_there')),
          content: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(missing),
          ),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: Text(_t('ok')),
            ),
          ],
        ),
      );
      return;
    }
    setState(() => _saving = true);
    final result = await context.read<HabitProvider>().createHabit(
      _habitNameCtrl.text.trim(),
      isDaily: _isDaily,
      icon: _selectedIcon,
      category: _selectedGoal,
      quote: _selectedQuote,
      frequencyType: _isDaily ? 'daily' : 'specific_days',
      specificDays: _isDaily ? null : List<int>.from(_selectedWeekdays),
      targetType: 'all',
    );

    if (!mounted) return;
    setState(() => _saving = false);
    debugPrint('[HABIT⚑ui] createHabit returned ${result.name}');
    switch (result) {
      case PlanWriteResult.saved:
        Navigator.of(context).pop();
      case PlanWriteResult.refusedByPlan:
        await showPaywall(context, feature: PaidFeature.habits);
      case PlanWriteResult.failed:
        // Not a plan matter: the sheet stays open so the habit can be retried.
        break;
    }
  }

  @override
  void dispose() {
    _habitNameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isFr = context
        .watch<LanguageProvider>()
        .languageCode
        .toLowerCase()
        .startsWith('fr');
    final days = isFr
        ? const ['L', 'M', 'M', 'J', 'V', 'S', 'D']
        : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final media = MediaQuery.of(context);

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
      child: Container(
        constraints: BoxConstraints(maxHeight: media.size.height * 0.88),
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        decoration: BoxDecoration(
          color: AppColors.background.withValues(alpha: 0.88),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          border: Border(
            top: BorderSide(
              color: AppColors.border.withValues(alpha: 0.30),
              width: 0.5,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _t('l16_create_habit'),
                    style: AppTypography.mono.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: AppColors.label,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionLabel(_t('l16_goal')),
                        const SizedBox(height: 8),
                        if (_goals.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.inputBackground,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.inputBorder),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _t('l16_create_a_goal_first_to_attach'),
                                    style: AppTypography.footnote.copyWith(
                                      fontSize: 13,
                                      color: AppColors.secondaryLabel,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                _InlineTextAction(
                                  label: _t('l16_create_goal'),
                                  onTap: _showCreateGoalDialog,
                                ),
                              ],
                            ),
                          )
                        else
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: _goals.map((goal) {
                              final selected = _selectedGoal == goal;
                              return _MiniPressScale(
                                onTap: () => setState(() => _selectedGoal = goal),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? AppColors.accentSurfaceSoft
                                        : AppColors.inputBackground,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: selected
                                          ? AppColors.selectionOutline
                                          : AppColors.inputBorder,
                                    ),
                                  ),
                                  child: Text(
                                    goal,
                                    style: AppTypography.caption1.copyWith(
                                      fontSize: 12,
                                      color: selected
                                          ? AppColors.label
                                          : AppColors.secondaryLabel,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        if (_goals.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          _InlineTextAction(
                            label: _t('l16_create_goal'),
                            onTap: _showCreateGoalDialog,
                          ),
                        ],
                        const SizedBox(height: 18),
                        _sheetTextField(
                          controller: _habitNameCtrl,
                          placeholder: _t('l16_habit_name_required'),
                          autofocus: widget.preset == null,
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          _t('l16_schedule'),
                          style: AppTypography.overline.copyWith(
                            fontSize: 12,
                            letterSpacing: 2,
                            color: AppColors.secondaryLabel.withValues(
                              alpha: 0.6,
                            ),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.inputBackground,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.inputBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _MiniPressScale(
                                onTap: () {
                                  setState(() {
                                    _isDaily = !_isDaily;
                                    if (_isDaily) _selectedWeekdays.clear();
                                  });
                                },
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedContainer(
                                      duration: const Duration(milliseconds: 140),
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(6),
                                        color: _isDaily
                                            ? AppColors.accentSurfaceStrong
                                            : AppColors.cardBackgroundStrong,
                                        border: Border.all(
                                          color: _isDaily
                                              ? AppColors.selectionOutline
                                              : AppColors.inputBorder,
                                          width: 1,
                                        ),
                                      ),
                                      child: _isDaily
                                          ? Icon(
                                              CupertinoIcons.checkmark,
                                              size: 13,
                                              color: AppColors.onAccent,
                                            )
                                          : null,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      _t('l16_daily'),
                                      style: AppTypography.body.copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.label,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: List.generate(7, (index) {
                                  // Store day-of-week as 0=Sun..6=Sat to match
                                  // the grid (day.weekday % 7) and the SQL
                                  // extract(dow). index 0..6 = Mon..Sun.
                                  final day = (index + 1) % 7;
                                  final selected = _selectedWeekdays.contains(day);
                                  final disabled = _isDaily;
                                  return _MiniPressScale(
                                    onTap: disabled
                                        ? null
                                        : () {
                                            setState(() {
                                              if (selected) {
                                                _selectedWeekdays.remove(day);
                                              } else {
                                                _selectedWeekdays.add(day);
                                              }
                                            });
                                          },
                                    child: Opacity(
                                      opacity: disabled ? 0.45 : 1,
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: selected
                                              ? AppColors.accentSurfaceSoft
                                              : AppColors.cardBackgroundStrong,
                                          border: Border.all(
                                            color: selected
                                                ? AppColors.selectionOutline
                                                : AppColors.inputBorder,
                                            width: 1,
                                          ),
                                        ),
                                        child: Text(
                                          days[index],
                                          style: AppTypography.caption1.copyWith(
                                            fontSize: 12,
                                            color: selected
                                                ? AppColors.label
                                                : AppColors.secondaryLabel,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          _t('l16_preset_habits'),
                          style: AppTypography.overline.copyWith(
                            fontSize: 12,
                            letterSpacing: 2,
                            color: AppColors.secondaryLabel.withValues(
                              alpha: 0.6,
                            ),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ..._presetItems.map((preset) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _MiniPressScale(
                              onTap: () => _applyPreset(preset),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppColors.cardBackgroundAlt,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 42,
                                      height: 42,
                                      decoration: BoxDecoration(
                                        color: AppColors.moduleIconBackground,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        _presetIcon(preset.icon),
                                        size: 20,
                                        color: AppColors.accentIcon,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _t(preset.title),
                                            style: AppTypography.body.copyWith(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.label,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            _t(preset.quote),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.footnote.copyWith(
                                              fontSize: 12,
                                              color: AppColors.secondaryLabel
                                                  .withValues(alpha: 0.72),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      _t(preset.category).toUpperCase(),
                                      style: AppTypography.caption1.copyWith(
                                        fontSize: 10,
                                        color: AppColors.tertiaryLabel
                                            .withValues(alpha: 0.72),
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 1.2,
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
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        color: AppColors.backgroundLight.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(14),
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(),
                        child: Text(
                          _t('cancel'),
                          style: AppTypography.mono.copyWith(
                            fontSize: 14,
                            color: AppColors.label,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        onPressed: _saving ? null : _addHabit,
                        child: Text(
                          _saving
                              ? (_t('creating'))
                              : (_t('create')),
                          style: AppTypography.mono.copyWith(
                            fontSize: 14,
                            color: Colors.black,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String label) => Text(
    label,
    style: AppTypography.body.copyWith(
      fontSize: 12,
      color: AppColors.secondaryLabel.withValues(alpha: 0.7),
      letterSpacing: 2,
      fontWeight: FontWeight.w700,
    ),
  );

}

class _HabitPresetItem {
  final String category;
  final String title;
  final String quote;
  final String icon;

  const _HabitPresetItem({
    required this.category,
    required this.title,
    required this.quote,
    required this.icon,
  });
}

class _MiniPressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _MiniPressScale({required this.child, required this.onTap});

  @override
  State<_MiniPressScale> createState() => _MiniPressScaleState();
}

class _MiniPressScaleState extends State<_MiniPressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!mounted || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.onTap,
          child: widget.child,
        ),
      ),
    );
  }
}

class _InlineTextAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _InlineTextAction({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return _MiniPressScale(
      onTap: onTap,
      child: Text(
        label,
        style: AppTypography.callout.copyWith(
          fontSize: 13,
          color: AppColors.accentIcon,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

Widget _sheetTextField({
  required TextEditingController controller,
  required String placeholder,
  bool autofocus = false,
  int maxLines = 1,
  ValueChanged<String>? onChanged,
}) {
  return Container(
    decoration: BoxDecoration(
      color: AppColors.inputBackground,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.inputBorder),
    ),
    child: CupertinoTextField(
      controller: controller,
      autofocus: autofocus,
      maxLines: maxLines,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      placeholder: placeholder,
      onChanged: onChanged,
      style: AppTypography.body.copyWith(
        fontSize: 16,
        color: AppColors.label,
        fontWeight: FontWeight.w500,
      ),
      placeholderStyle: AppTypography.body.copyWith(
        fontSize: 16,
        color: AppColors.secondaryLabel.withValues(alpha: 0.72),
      ),
      decoration: const BoxDecoration(),
    ),
  );
}
