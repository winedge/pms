import 'package:flutter/material.dart';

import '../data/models.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

class StartHerePage extends StatelessWidget {
  const StartHerePage({super.key});

  static const _steps = [
    (
      AppPage.issues,
      'Request',
      'A client reports something. Create an issue with a clear description.',
    ),
    (
      AppPage.issues,
      'Triage',
      'Check whether it happened before, and set how serious it is.',
    ),
    (
      AppPage.projects,
      'Project',
      'Find the project to see its client, owner, tasks and demos.',
    ),
    (
      AppPage.work,
      'Owned task',
      'Every task has one owner, a next action, and a due date or "Needs date".',
    ),
    (
      AppPage.work,
      'Daily update',
      'At the end of the day, write what you completed or what blocks you.',
    ),
    (
      AppPage.work,
      'Review',
      'Move finished work to Needs review. The reviewer adds a comment.',
    ),
    (
      AppPage.issues,
      'Close and learn',
      'Describe the fix and confirm it works, so the next person can find it.',
    ),
  ];

  static const _meanings = {
    TaskStatus.draft: 'Not confirmed yet.',
    TaskStatus.ready: 'Has an owner and a next action. Work can start.',
    TaskStatus.inProgress: 'The owner is working on it.',
    TaskStatus.needsReview: 'Finished, and waiting for a decision.',
    TaskStatus.blocked: 'Cannot continue until something is cleared.',
    TaskStatus.done: 'Completed, with a note about the result.',
    TaskStatus.cancelled: 'Stopped, with the reason kept.',
  };

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Start here',
    children: [
      const Text('New to the team?', style: AppText.title),
      const Text(
        "Seven steps take work from a request to a finished fix.",
        style: AppText.small,
      ),
      for (final (i, (page, title, detail)) in _steps.indexed)
        AppCard(
          onTap: () => goTo(context, page),
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: AppColors.mintSoft,
                  child: Text(
                    '${i + 1}',
                    style: AppText.strong.copyWith(
                      color: AppColors.emeraldDark,
                    ),
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppText.strong),
                      Text(detail, style: AppText.small),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.slate),
              ],
            ),
          ],
        ),
      AppCard(
        title: 'What each status means',
        children: [
          for (final MapEntry(key: status, value: meaning) in _meanings.entries)
            CardRow(status.label, meaning),
        ],
      ),
      const AppCard(
        title: 'Need help?',
        children: [
          Text(
            "Ask the project's owner. Their name is on the project's Overview tab.",
          ),
        ],
      ),
    ],
  );
}
