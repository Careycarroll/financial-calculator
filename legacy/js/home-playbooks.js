// ===================================================================
// HOME SEQUENTIAL PLAYBOOKS
// Interactive step-by-step workflows answering common investor questions
// ===================================================================

const PLAYBOOKS = [
  {
    id: 'discover-etfs',
    icon: '🔍',
    question: 'Discover & Pick High-Upside, Diversifying ETFs',
    subtitle: 'Find asymmetric upside candidates, verify low correlation, check factor drivers, and optimize weights.',
    steps: [
      {
        num: 1,
        title: 'Screen for Upside Leaders',
        tool: 'Fund Screener & Rankings',
        href: 'asset-analytics/fund-screener.html',
        desc: 'Filter by asset class & expense ceiling, then rank by Sortino Ratio, Up Capture (>100%), and Jensen\'s Alpha.'
      },
      {
        num: 2,
        title: 'Verify True Diversification',
        tool: 'Asset Correlations',
        href: 'asset-analytics/asset-correlations.html',
        desc: 'Check pairwise correlations against your core holdings (e.g. VOO/QQQ). Target < 0.40 for genuine diversification.'
      },
      {
        num: 3,
        title: 'Inspect Return Drivers',
        tool: 'Factor Analysis',
        href: 'fund-regression/factor-analysis.html',
        desc: 'Confirm whether upside comes from Momentum (MOM), Small-Cap (SMB), Value (HML), or Quality (RMW) tilts.'
      },
      {
        num: 4,
        title: 'Optimize & Exploit',
        tool: 'Efficient Frontier Studio',
        href: 'portfolio-optimization/efficient-frontier.html',
        desc: 'Test your shortlisted ETFs to see if they push the Tangency Portfolio higher, or rotate via Momentum Rotation.'
      }
    ]
  },
  {
    id: 'build-portfolio',
    icon: '🏗️',
    question: 'Build & Stress-Test a Long-Term Portfolio',
    subtitle: 'From mathematical weight optimization to historical backtesting, crisis stress tests, and Monte Carlo survival.',
    steps: [
      {
        num: 1,
        title: 'Compute Optimal Weights',
        tool: 'Portfolio Optimization',
        href: 'portfolio-optimization/portfolio-optimization.html',
        desc: 'Compare Mean-Variance, Risk Parity, and Hierarchical Risk Parity (HRP) with Ledoit-Wolf shrinkage.'
      },
      {
        num: 2,
        title: 'Backtest Rebalancing',
        tool: 'Portfolio Backtest',
        href: 'portfolio-backtest/index.html',
        desc: 'Simulate historical CAGR, maximum drawdown, and rebalancing cadence with real cash flows.'
      },
      {
        num: 3,
        title: 'Stress-Test Crises',
        tool: 'Market Stress Testing',
        href: 'pages/market-stress.html',
        desc: 'Replay 2008 GFC, 2000 Dot-com, and 2020 COVID shocks to inspect peak-to-trough drawdowns and VaR.'
      },
      {
        num: 4,
        title: 'Project Future Odds',
        tool: 'Monte Carlo Simulation',
        href: 'monte-carlo/index.html',
        desc: 'Run 1,000+ stochastic trials (including fat-tail Student-t) to verify long-term survival probabilities.'
      }
    ]
  },
  {
    id: 'audit-fund',
    icon: '🕵️',
    question: 'Audit an Active Fund vs. Low-Cost ETFs',
    subtitle: 'Separate genuine managerial skill from expensive beta, replicate exposures cheaply, and quantify fee drag.',
    steps: [
      {
        num: 1,
        title: 'Decompose Factor Beta',
        tool: 'Multi-Factor Regression',
        href: 'fund-regression/index.html',
        desc: 'Run CAPM, Fama-French 5-Factor, or Carhart 4-Factor regressions to check if Alpha is statistically significant.'
      },
      {
        num: 2,
        title: 'Test Timing vs. Selection',
        tool: 'Manager Performance',
        href: 'fund-regression/manager-performance.html',
        desc: 'Use Treynor-Mazuy & Henriksson-Merton models to see if the manager actually times markets or just rides beta.'
      },
      {
        num: 3,
        title: 'Synthetically Replicate',
        tool: 'Factor Matching',
        href: 'fund-regression/factor-matching.html',
        desc: 'Solve for a low-cost ETF basket that replicates the active fund\'s factor exposures with minimal tracking error.'
      },
      {
        num: 4,
        title: 'Quantify Fee Drag',
        tool: 'DCA & Fee Drag',
        href: 'dca-comparator/index.html',
        desc: 'Compare 10–30 year terminal wealth between the high-fee fund and the low-cost ETF replication.'
      }
    ]
  },
  {
    id: 'plan-retirement',
    icon: '🛡️',
    question: 'Plan Retirement & Safe Withdrawals',
    subtitle: 'Calculate your FIRE number, map career glide paths, and stress-test dynamic withdrawal guardrails.',
    steps: [
      {
        num: 1,
        title: 'Find Your Target Number',
        tool: 'FIRE Calculator',
        href: 'pages/fire.html',
        desc: 'Model LeanFIRE, FatFIRE, and CoastFIRE milestones based on your savings rate and annual expenses.'
      },
      {
        num: 2,
        title: 'Map Milestone Funding',
        tool: 'Goal-Based Wealth Planning',
        href: 'monte-carlo/financial-goals.html',
        desc: 'Assign priority buckets (Essential vs. Aspirational) and glide paths across your pre-retirement horizon.'
      },
      {
        num: 3,
        title: 'Stress-Test Withdrawals',
        tool: 'Retirement Drawdown',
        href: 'pages/drawdown-engine.html',
        desc: 'Test Bengen 4% vs. Guyton-Klinger dynamic guardrails and SECURE 2.0 RMD sweeps against sequence risk.'
      }
    ]
  }
];

(function () {
  const container = document.getElementById('home-playbooks');
  if (!container) return;

  let activeId = null;

  function render() {
    const activePlaybook = PLAYBOOKS.find((p) => p.id === activeId);

    const pillsHtml = PLAYBOOKS.map((p) => {
      const isActive = p.id === activeId;
      return `
        <button
          type="button"
          class="playbook-pill ${isActive ? 'active' : ''}"
          data-playbook="${p.id}"
          aria-expanded="${isActive}"
        >
          <span class="playbook-pill-icon">${p.icon}</span>
          <span class="playbook-pill-text">${p.question}</span>
          <span class="playbook-pill-chevron">${isActive ? '▲' : '▼'}</span>
        </button>
      `;
    }).join('');

    let detailHtml = '';
    if (activePlaybook) {
      const stepsHtml = activePlaybook.steps
        .map(
          (s, idx) => `
          <a href="${s.href}" class="playbook-step-card">
            <div class="playbook-step-top">
              <span class="playbook-step-num">Step ${s.num}</span>
              <span class="playbook-step-arrow">${idx < activePlaybook.steps.length - 1 ? '→' : '✓'}</span>
            </div>
            <div class="playbook-step-title">${s.title}</div>
            <div class="playbook-step-tool">${s.tool}</div>
            <p class="playbook-step-desc">${s.desc}</p>
          </a>
        `
        )
        .join('');

      detailHtml = `
        <div class="playbook-detail-panel">
          <div class="playbook-detail-header">
            <div>
              <h3 class="playbook-detail-title">${activePlaybook.icon} ${activePlaybook.question}</h3>
              <p class="playbook-detail-sub">${activePlaybook.subtitle}</p>
            </div>
            <button type="button" class="playbook-close-btn" id="playbook-close-btn" title="Collapse guide">&times;</button>
          </div>
          <div class="playbook-steps-grid">
            ${stepsHtml}
          </div>
        </div>
      `;
    }

    container.innerHTML = `
      <div class="playbooks-header-row">
        <span class="playbooks-label">🧭 Guided Playbooks</span>
        <span class="playbooks-hint">Select a question for a step-by-step workflow</span>
      </div>
      <div class="playbooks-pills-row">
        ${pillsHtml}
      </div>
      ${detailHtml}
    `;

    container.querySelectorAll('.playbook-pill').forEach((btn) => {
      btn.addEventListener('click', () => {
        const id = btn.getAttribute('data-playbook');
        activeId = activeId === id ? null : id;
        render();
      });
    });

    const closeBtn = document.getElementById('playbook-close-btn');
    if (closeBtn) {
      closeBtn.addEventListener('click', () => {
        activeId = null;
        render();
      });
    }
  }

  render();
})();
