/// Preset investing objective driving goal-scoped schema selection inside
/// the External AI Objective Brief workflow.
enum ObjectivePreset {
  retirementFire,
  portfolioConstruction,
  factorTailRisk,
  taxOptimization,
  incomeLadder,
  custom,
}

extension ObjectivePresetMeta on ObjectivePreset {
  String get label => switch (this) {
        ObjectivePreset.retirementFire => 'Retirement / FIRE Plan',
        ObjectivePreset.portfolioConstruction => 'Portfolio Construction & Rebalance',
        ObjectivePreset.factorTailRisk => 'Factor & Tail-Risk Audit',
        ObjectivePreset.taxOptimization => 'Tax Optimization (Roth / Location / TLH)',
        ObjectivePreset.incomeLadder => 'Income & Bond / TIPS Ladder',
        ObjectivePreset.custom => 'Custom Objective',
      };

  String get shortLabel => switch (this) {
        ObjectivePreset.retirementFire => 'Retirement / FIRE',
        ObjectivePreset.portfolioConstruction => 'Portfolio Build',
        ObjectivePreset.factorTailRisk => 'Factor & Tail Risk',
        ObjectivePreset.taxOptimization => 'Tax Optimization',
        ObjectivePreset.incomeLadder => 'Income & TIPS',
        ObjectivePreset.custom => 'Custom',
      };

  /// Goal-scoped deterministic engine `toolId`s attached in full JSON Schema
  /// form to keep the Master Prompt tight and accurate.
  List<String> get scopedToolIds => switch (this) {
        ObjectivePreset.retirementFire => const [
            'retirement_fire',
            'monte_carlo',
            'dynamic_withdrawal',
            'social_security',
            'tips_ladder',
            'balance_sheet',
            'tax_phase2',
          ],
        ObjectivePreset.portfolioConstruction => const [
            'portfolio_backtest',
            'portfolio_optimizer',
            'black_litterman',
            'tactical_allocation',
            'capm',
            'trading_friction',
            'dca',
          ],
        ObjectivePreset.factorTailRisk => const [
            'factor_xray',
            'factor_regression',
            'tail_risk',
            'regime_switching',
            'pca',
            'synthetic_benchmark',
            'manager_performance',
          ],
        ObjectivePreset.taxOptimization => const [
            'tax_loss_harvesting',
            'tax_location',
            'tax_phase2',
            'roth_traditional',
            'trading_friction',
            'balance_sheet',
          ],
        ObjectivePreset.incomeLadder => const [
            'tips_ladder',
            'social_security',
            'fixed_income',
            'dynamic_withdrawal',
            'retirement_fire',
            'fx_decomposition',
          ],
        ObjectivePreset.custom => const [
            'portfolio_backtest',
            'portfolio_optimizer',
            'monte_carlo',
            'factor_xray',
            'retirement_fire',
            'tail_risk',
          ],
      };
}

/// Structured user investing objective persisted under `fc_investing_objective_v1`.
class InvestingObjective {
  final ObjectivePreset preset;
  final int horizonYears;
  final String targetGoal;
  final String riskTolerance;
  final String accountMix;
  final String constraintsAndQuestions;
  final String? updatedAt;

  const InvestingObjective({
    this.preset = ObjectivePreset.portfolioConstruction,
    this.horizonYears = 15,
    this.targetGoal = '',
    this.riskTolerance = 'Moderate (up to ~20-25% max drawdown)',
    this.accountMix = '',
    this.constraintsAndQuestions = '',
    this.updatedAt,
  });

  InvestingObjective copyWith({
    ObjectivePreset? preset,
    int? horizonYears,
    String? targetGoal,
    String? riskTolerance,
    String? accountMix,
    String? constraintsAndQuestions,
    String? updatedAt,
  }) =>
      InvestingObjective(
        preset: preset ?? this.preset,
        horizonYears: (horizonYears ?? this.horizonYears).clamp(1, 80),
        targetGoal: targetGoal ?? this.targetGoal,
        riskTolerance: riskTolerance ?? this.riskTolerance,
        accountMix: accountMix ?? this.accountMix,
        constraintsAndQuestions:
            constraintsAndQuestions ?? this.constraintsAndQuestions,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'preset': preset.name,
        'horizonYears': horizonYears,
        'targetGoal': targetGoal,
        'riskTolerance': riskTolerance,
        'accountMix': accountMix,
        'constraintsAndQuestions': constraintsAndQuestions,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };

  factory InvestingObjective.fromJson(Map<String, dynamic> json) {
    final rawPreset = json['preset']?.toString();
    final preset = ObjectivePreset.values
            .where((p) => p.name == rawPreset)
            .firstOrNull ??
        ObjectivePreset.portfolioConstruction;
    final rawHorizon = json['horizonYears'];
    final horizon = rawHorizon is num ? rawHorizon.round().clamp(1, 80) : 15;
    return InvestingObjective(
      preset: preset,
      horizonYears: horizon,
      targetGoal: json['targetGoal']?.toString() ?? '',
      riskTolerance: json['riskTolerance']?.toString() ??
          'Moderate (up to ~20-25% max drawdown)',
      accountMix: json['accountMix']?.toString() ?? '',
      constraintsAndQuestions:
          json['constraintsAndQuestions']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString(),
    );
  }
}

/// Explicit opt-in privacy switches controlling which workspace context
/// enters the generated External AI Master Prompt.
class ExternalAiContextOptions {
  final bool includePortfolio;
  final bool includeTickers;
  final bool includePinnedRuns;
  final bool includePersonalFinances;
  final bool includeHypotheses;
  final bool includeToolManifest;

  const ExternalAiContextOptions({
    this.includePortfolio = true,
    this.includeTickers = true,
    this.includePinnedRuns = false,
    this.includePersonalFinances = false,
    this.includeHypotheses = false,
    this.includeToolManifest = true,
  });

  ExternalAiContextOptions copyWith({
    bool? includePortfolio,
    bool? includeTickers,
    bool? includePinnedRuns,
    bool? includePersonalFinances,
    bool? includeHypotheses,
    bool? includeToolManifest,
  }) =>
      ExternalAiContextOptions(
        includePortfolio: includePortfolio ?? this.includePortfolio,
        includeTickers: includeTickers ?? this.includeTickers,
        includePinnedRuns: includePinnedRuns ?? this.includePinnedRuns,
        includePersonalFinances:
            includePersonalFinances ?? this.includePersonalFinances,
        includeHypotheses: includeHypotheses ?? this.includeHypotheses,
        includeToolManifest: includeToolManifest ?? this.includeToolManifest,
      );
}
