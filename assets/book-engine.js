/* ==========================================================================
   Purely Functional Reactive 3D Engines — Shared Viewer Engine v2 (book-engine.js)
   Inherited from calcmath v2 + pfr3d extensions (sharedStoragePrefix /
   storagePrefix key separation, GA/NSA/Order MathML symbols, \osub optional
   type-subscript toggle, Haskell/WGSL code blocks, :::demo WebGPU host bridge)
   Classic <script> (IIFE) exposing window.BookEngine for file:// & GitHub Pages
   ========================================================================== */
(function (global) {
  "use strict";

  /* ------------------------------------------------------------------------
     1. I18N Dictionary (Single Source for All UI Text & Punctuation)
     ------------------------------------------------------------------------ */
  const I18N = {
    ja: {
      langCode: "ja",
      langLabel: "日本語",
      langShort: "JA",
      themes: { paper: "紙", sepia: "セピア", ink: "墨" },
      tocBtn: "目次",
      drawerTitleToc: "目次",
      tocChaptersHeading: "章・付録",
      tocSectionsHeading: "この章の目次",
      tocSearchPlaceholder: "法則名・ID で全章検索…",
      tocSearchClear: "検索をクリア",
      tocSearchCount: (n, total) => `${n} 件ヒット（全 ${total} 件）`,
      tocSearchEmpty: "該当する法則・宣言はありません。",
      tocSearchSecLabel: (sec) => `${sec}節`,
      hideHints: "ヒント隠し",
      hintPeekTitle: "クリックでヒントを表示／隠す",
      hintMaskedCue: "···",
      showOsub: "型添字",
      showOsubTitle: "省略可能な型添字を表示／非表示",
      showIds: "ID表示",
      dagOk: (n) => `DAG 正常 (${n})`,
      dagOkWithPreview: (n, p) => `DAG 正常 (${n} · 予告 ${p})`,
      dagErr: (e) => `DAG エラー (${e})`,
      dagChaptersNote: (c, p) => p > 0 ? `検証対象: 全 ${c} 章・付録（登録順の広域 DAG・仕様↔証明接続 ${p} 件）` : `検証対象: 全 ${c} 章・付録（登録順の広域 DAG）`,
      proofLabel: "証明",
      codeCopy: "コピー",
      codeCopied: "コピー済み",
      demoBadgeWebGPU: "WebGPU ライブデモ",
      demoBadgePreview: "プレビュー",
      demoLaunch: "デモを起動",
      demoPause: "一時停止",
      demoResume: "再開",
      demoReset: "リセット",
      demoStop: "終了",
      demoLoading: "シェーダ読み込み中…",
      demoPlaceholderNote: "（対応するシェーダ実装は該当章で組み込まれます）",
      demoFallbackGuide: "WebGPU ライブデモは HTTPS またはローカルサーバ（例：python3 -m http.server 経由の http://localhost:...）で開いた対応ブラウザで動作します。",
      demoFallbackGuideNoGpu: "このブラウザ／OS 環境では WebGPU（navigator.gpu）が利用できません。Google Chrome / Microsoft Edge、または macOS 26 以降の Safari でお試しください。",
      kinds: {
        axiom: "公理",
        rule: "原始規則",
        def: "定義",
        sugar: "構文略記",
        derived: "導出規則",
        lemma: "補題",
        theorem: "定理",
        meta: "メタ定理"
      },
      emptyDeps: {
        axiom: "体系の公理（前提なし）",
        rule: "原始推論規則（前提なし）",
        def: "基本定義（前提なし）",
        sugar: "構文略記・構文糖衣（前提なし）",
        meta: "前提の記録なし（付録参照）",
        derived: "前提の記録なし",
        lemma: "前提の記録なし",
        theorem: "前提の記録なし"
      },
      sourceKinds: {
        decl: "宣言",
        proof: "証明",
        body: "本文",
        proves: "証明対象"
      },
      formatNote: (s) => `（${s}）`,
      endnoteDash: "—— ",
      drawerMeta: (chapterLabel, sec, id, isOtherChapter, ext) => {
        if (ext) return `(${ext} / ${id})`;
        const secPart = sec ? `${sec}節` : "";
        if (isOtherChapter && chapterLabel) {
          return secPart ? `(${chapterLabel} · ${secPart} / ${id})` : `(${chapterLabel} / ${id})`;
        }
        return secPart ? `(${secPart} / ${id})` : `(${id})`;
      },
      drawerTitleRef: "参照リファレンス",
      drawerTitleDag: "DAG 依存検証レポート",
      drawerBack: "← 戻る",
      drawerClose: "閉じる",
      drawerJump: "本文の位置へ移動",
      drawerJumpChapter: (chLabel) => `${chLabel} へ移動`,
      drawerProvesHeading: "証明対象の仕様",
      drawerProvedByHeading: "この法則の証明",
      drawerDepsHeading: "前提とする法則",
      drawerUsedByHeading: "この法則を参照している項目",
      drawerNoUsedBy: "参照している項目なし",
      drawerMissing: (id) => `未定義の参照 ID です: ${id}`,
      practiceToggle: "ステップ演習",
      practiceExit: "演習を終了",
      practiceHint: "次のヒント",
      practiceStep: "次の式",
      practiceAll: "すべて表示",
      practiceReset: "最初に戻す",
      practiceCounter: (cur, max) => `ステップ ${cur} / ${max}`,
      dagStats: {
        decls: "宣言数",
        edges: "依存エッジ",
        errors: "エラー件数",
        previews: "本文の予告参照"
      },
      dagSections: {
        duplicates: "重複定義 ID エラー",
        undefined: "未定義の参照",
        forward: "前方依存エラー（未出の法則に依存）",
        cycles: "循環依存エラー",
        previews: "本文・非依存参照での予告言及（エラー外）",
        none: "該当なし"
      },
      dagDupItem: (id, ch1, ch2) => `${id}（${ch1} と ${ch2} で重複）`,
      dagSelfCycle: (id) => `${id} → ${id}（証明内の自己参照）`,
      dagSelfProves: (id) => `${id} ⇐ ${id}（proves の自己参照）`,
      dagIndirectCycle: (path) => `${Array.isArray(path) ? path.join(" → ") : path}（間接循環）`,
      dagProvesCycle: (pathStr) => `${pathStr}（仕様↔証明をまたぐ循環）`,
      dagForwardItem: (from, to, kindLabel) => `${from}（${kindLabel}） → ${to}`,
      dagUndefItem: (where, id) => `${where}: @${id}`,
      dagPreviewItem: (where, id) => `${where} → ${id}`
    },
    en: {
      langCode: "en",
      langLabel: "English",
      langShort: "EN",
      themes: { paper: "Paper", sepia: "Sepia", ink: "Ink" },
      tocBtn: "Contents",
      drawerTitleToc: "Contents",
      tocChaptersHeading: "Chapters & Appendices",
      tocSectionsHeading: "In This Chapter",
      tocSearchPlaceholder: "Search laws & IDs across chapters…",
      tocSearchClear: "Clear search",
      tocSearchCount: (n, total) => `${n} ${n === 1 ? "match" : "matches"} (of ${total})`,
      tocSearchEmpty: "No matching declarations found.",
      tocSearchSecLabel: (sec) => `Sec. ${sec}`,
      hideHints: "Hide Hints",
      hintPeekTitle: "Click to reveal / hide hint",
      hintMaskedCue: "···",
      showOsub: "Type Subscripts",
      showOsubTitle: "Show / hide optional type subscripts",
      showIds: "Show IDs",
      dagOk: (n) => `DAG OK (${n})`,
      dagOkWithPreview: (n, p) => `DAG OK (${n} · ${p} ${p === 1 ? "preview" : "previews"})`,
      dagErr: (e) => `DAG Errors (${e})`,
      dagChaptersNote: (c, p) => p > 0 ? `Scope: ${c} registered chapters / appendices (global DAG · ${p} spec↔proof ${p === 1 ? "link" : "links"})` : `Scope: ${c} registered chapters / appendices (global DAG)`,
      proofLabel: "Proof",
      codeCopy: "Copy",
      codeCopied: "Copied",
      demoBadgeWebGPU: "WebGPU Live Demo",
      demoBadgePreview: "Preview",
      demoLaunch: "Launch Demo",
      demoPause: "Pause",
      demoResume: "Resume",
      demoReset: "Reset",
      demoStop: "Stop",
      demoLoading: "Loading shader…",
      demoPlaceholderNote: "(The corresponding WGSL shader will be bundled with this chapter.)",
      demoFallbackGuide: "Interactive WebGPU demos require HTTPS or a local server (e.g., http://localhost:... via python3 -m http.server) in a WebGPU-capable browser.",
      demoFallbackGuideNoGpu: "WebGPU (navigator.gpu) is unavailable in this browser/OS environment. Please try Google Chrome, Microsoft Edge, or Safari on macOS 26 or later.",
      kinds: {
        axiom: "Axiom",
        rule: "Primitive Rule",
        def: "Definition",
        sugar: "Syntax Sugar",
        derived: "Derived Rule",
        lemma: "Lemma",
        theorem: "Theorem",
        meta: "Meta-Theorem"
      },
      emptyDeps: {
        axiom: "Axiom of the system (no premises)",
        rule: "Primitive inference rule (no premises)",
        def: "Definition (no premises)",
        sugar: "Syntactic abbreviation (no premises)",
        meta: "No recorded premises (see Appendix)",
        derived: "No recorded premises",
        lemma: "No recorded premises",
        theorem: "No recorded premises"
      },
      sourceKinds: {
        decl: "declaration",
        proof: "proof",
        body: "prose",
        proves: "proves"
      },
      formatNote: (s) => ` (${s})`,
      endnoteDash: "— ",
      drawerMeta: (chapterLabel, sec, id, isOtherChapter, ext) => {
        if (ext) return `(${ext} / ${id})`;
        const secPart = sec ? `§${sec}` : "";
        if (isOtherChapter && chapterLabel) {
          return secPart ? `(${chapterLabel} · ${secPart} / ${id})` : `(${chapterLabel} / ${id})`;
        }
        return secPart ? `(${secPart} / ${id})` : `(${id})`;
      },
      drawerTitleRef: "Reference",
      drawerTitleDag: "DAG Verification Report",
      drawerBack: "← Back",
      drawerClose: "Close",
      drawerJump: "Jump to location",
      drawerJumpChapter: (chLabel) => `Jump to ${chLabel}`,
      drawerProvesHeading: "Proves",
      drawerProvedByHeading: "Proved by",
      drawerDepsHeading: "Depends on",
      drawerUsedByHeading: "Referenced by",
      drawerNoUsedBy: "No references found",
      drawerMissing: (id) => `Undefined reference ID: ${id}`,
      practiceToggle: "Step Practice",
      practiceExit: "Exit Practice",
      practiceHint: "Next Hint",
      practiceStep: "Next Step",
      practiceAll: "Show All",
      practiceReset: "Reset",
      practiceCounter: (cur, max) => `Step ${cur} / ${max}`,
      dagStats: {
        decls: "Declarations",
        edges: "Dependency Edges",
        errors: "Errors",
        previews: "Forward Previews"
      },
      dagSections: {
        duplicates: "Duplicate ID Errors",
        undefined: "Undefined References",
        forward: "Forward Dependency Errors",
        cycles: "Cyclic Dependency Errors",
        previews: "Forward Previews in Prose / @ref (non-error)",
        none: "None"
      },
      dagDupItem: (id, ch1, ch2) => `${id} (duplicated in ${ch1} and ${ch2})`,
      dagSelfCycle: (id) => `${id} → ${id} (self-reference in proof)`,
      dagSelfProves: (id) => `${id} ⇐ ${id} (self-reference in proves)`,
      dagIndirectCycle: (path) => `${Array.isArray(path) ? path.join(" → ") : path} (indirect cycle)`,
      dagProvesCycle: (pathStr) => `${pathStr} (spec↔proof cycle)`,
      dagForwardItem: (from, to, kindLabel) => `${from} (${kindLabel}) → ${to}`,
      dagUndefItem: (where, id) => `${where}: @${id}`,
      dagPreviewItem: (where, id) => `${where} → ${id}`
    }
  };

  function normalizeLang(lang) {
    const code = String(lang || "ja").toLowerCase();
    return code.startsWith("en") ? "en" : "ja";
  }

  function getLangPack(lang) {
    return I18N[normalizeLang(lang)] || I18N.ja;
  }

  /* ------------------------------------------------------------------------
     1.5 Multi-Chapter & Registry Store (content/ja/*.ja.js, content/en/*.en.js)
     ------------------------------------------------------------------------ */
  const chapterOrder = [];
  const chapterStore = Object.create(null);
  const registeredRegistries = Object.create(null);

  function registerChapter(arg1, arg2, arg3, arg4) {
    let chapterId;
    let lang;
    let content;
    let meta;

    if (arguments.length === 2) {
      chapterId = "__default__";
      lang = normalizeLang(arg1);
      content = arg2;
      meta = {};
    } else {
      chapterId = String(arg1 || "__default__");
      lang = normalizeLang(arg2);
      content = arg3;
      meta = (arg4 && typeof arg4 === "object") ? arg4 : {};
    }

    if (!chapterStore[chapterId]) {
      chapterStore[chapterId] = Object.create(null);
      chapterOrder.push(chapterId);
    }
    const text = Array.isArray(content) ? content.join("\n") : String(content || "");
    chapterStore[chapterId][lang] = { text, meta };
  }

  function registerRegistry(lang, map) {
    const code = normalizeLang(lang);
    registeredRegistries[code] = Object.assign(registeredRegistries[code] || Object.create(null), map || {});
  }

  /* ------------------------------------------------------------------------
     2. Low-level Utilities & Balanced Bracket Scanner
     ------------------------------------------------------------------------ */
  function escHtml(s) {
    return String(s)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function readBalanced(str, startIdx, openCh, closeCh) {
    if (str[startIdx] !== openCh) return null;
    let depth = 0;
    let i = startIdx;
    while (i < str.length) {
      const ch = str[i];
      if (ch === "\\" && i + 1 < str.length) {
        i += 2;
        continue;
      }
      if (ch === openCh) depth++;
      else if (ch === closeCh) {
        depth--;
        if (depth === 0) {
          return {
            content: str.slice(startIdx + 1, i),
            end: i + 1
          };
        }
      }
      i++;
    }
    return null;
  }

  /* ------------------------------------------------------------------------
     3. Recursive-Descent Native MathML Core Parser (texToMathML)
     ------------------------------------------------------------------------ */
  const TEX_SYMBOLS = {
    equiv: "≡",
    nequiv: "≢",
    Leftrightarrow: "⇔",
    iff: "⟺",
    Rightarrow: "⇒",
    implies: "⟹",
    Leftarrow: "⇐",
    to: "→",
    rightarrow: "→",
    leftarrow: "←",
    leftrightarrow: "↔",
    mapsto: "↦",
    hookrightarrow: "↪",
    hookleftarrow: "↩",
    uparrow: "↑",
    downarrow: "↓",
    lor: "∨",
    vee: "∨",
    land: "∧",
    wedge: "∧",
    bigvee: "⋁",
    bigwedge: "⋀",
    neg: "¬",
    lnot: "¬",
    bot: "⊥",
    top: "⊤",
    vdash: "⊢",
    dashv: "⊣",
    nvdash: "⊬",
    models: "⊨",
    nvDash: "⊭",
    triangleq: "≜",
    doteq: "≐",
    colon: ":",
    forall: "∀",
    exists: "∃",
    sum: "∑",
    prod: "∏",
    int: "∫",
    iint: "∬",
    oint: "∮",
    times: "×",
    cdot: "·",
    circ: "∘",
    oplus: "⊕",
    otimes: "⊗",
    bigoplus: "⨁",
    bigotimes: "⨂",
    pm: "±",
    mp: "∓",
    in: "∈",
    notin: "∉",
    ni: "∋",
    subseteq: "⊆",
    supseteq: "⊇",
    subset: "⊂",
    supset: "⊃",
    subsetneq: "⊊",
    supsetneq: "⊋",
    sqsubseteq: "⊑",
    sqsupseteq: "⊒",
    sqcap: "⊓",
    sqcup: "⊔",
    bigsqcap: "⨅",
    bigsqcup: "⨆",
    cap: "∩",
    cup: "∪",
    bigcap: "⋂",
    bigcup: "⋃",
    setminus: "∖",
    backslash: "\\",
    emptyset: "∅",
    varnothing: "∅",
    le: "≤",
    leq: "≤",
    ge: "≥",
    geq: "≥",
    neq: "≠",
    ne: "≠",
    prec: "≺",
    succ: "≻",
    preceq: "⪯",
    succeq: "⪰",
    lhd: "⊲",
    rhd: "⊳",
    triangleleft: "◁",
    triangleright: "▷",
    triangle: "△",
    Box: "□",
    sim: "∼",
    simeq: "≃",
    approx: "≈",
    cong: "≅",
    propto: "∝",
    mid: "∣",
    parallel: "∥",
    dots: "…",
    ldots: "…",
    cdots: "⋯",
    vdots: "⋮",
    ddots: "⋱",
    langle: "⟨",
    rangle: "⟩",
    llbracket: "⟦",
    rrbracket: "⟧",
    llparenthesis: "⦇",
    rrparenthesis: "⦈",
    lparenthesis: "⦅",
    rparenthesis: "⦆",
    llens: "⦉",
    rlens: "⦊",
    lfloor: "⌊",
    rfloor: "⌋",
    lceil: "⌈",
    rceil: "⌉",
    vert: "|",
    Vert: "‖",
    Gamma: "Γ",
    Delta: "Δ",
    Theta: "Θ",
    Lambda: "Λ",
    Xi: "Ξ",
    Pi: "Π",
    Sigma: "Σ",
    Upsilon: "Υ",
    Phi: "Φ",
    Psi: "Ψ",
    Omega: "Ω",
    alpha: "α",
    beta: "β",
    gamma: "γ",
    delta: "δ",
    epsilon: "ϵ",
    varepsilon: "ε",
    zeta: "ζ",
    eta: "η",
    theta: "θ",
    vartheta: "ϑ",
    iota: "ι",
    kappa: "κ",
    lambda: "λ",
    mu: "μ",
    nu: "ν",
    xi: "ξ",
    pi: "π",
    rho: "ρ",
    sigma: "σ",
    tau: "τ",
    upsilon: "υ",
    phi: "ϕ",
    varphi: "φ",
    chi: "χ",
    psi: "ψ",
    omega: "ω",
    ell: "ℓ",
    infty: "∞",
    partial: "∂",
    nabla: "∇",
    prime: "′",
    star: "⋆",
    dagger: "†",
    perp: "⊥"
  };

  const IDENT_SYMBOLS = new Set([
    "bot", "top", "emptyset", "varnothing", "ell", "infty",
    "Gamma", "Delta", "Theta", "Lambda", "Xi", "Pi", "Sigma", "Upsilon", "Phi", "Psi", "Omega",
    "alpha", "beta", "gamma", "delta", "epsilon", "varepsilon", "zeta", "eta",
    "theta", "vartheta", "iota", "kappa", "lambda", "mu", "nu", "xi", "pi",
    "rho", "sigma", "tau", "upsilon", "phi", "varphi", "chi", "psi", "omega"
  ]);

  const OPERATOR_WORDS = new Set([
    "ker", "min", "max", "arg", "exp", "sin", "cos", "tan", "sinh", "cosh", "arccos",
    "log", "ln", "det", "dim", "lim", "sup", "inf", "id", "st"
  ]);

  const NOT_COMBO = {
    equiv: "≢",
    "=": "≠",
    in: "∉",
    subseteq: "⊈",
    subset: "⊄",
    sqsubseteq: "⋢",
    preceq: "⋠",
    succeq: "⋡",
    sim: "≁",
    simeq: "≄",
    approx: "≉",
    vdash: "⊬",
    models: "⊭"
  };

  const TEX_SPACES = {
    qquad: "2em",
    quad: "1em",
    ";": "0.278em",
    ":": "0.222em",
    ",": "0.167em",
    "!": "-0.167em",
    " ": "0.25em"
  };

  const SIZE_MODIFIERS = new Set([
    "left", "right", "big", "Big", "bigl", "bigr",
    "Bigl", "Bigr", "bigg", "Bigg", "biggl", "biggr", "Biggl", "Biggr"
  ]);

  const MATH_CAL = { "A": "\u{1D49C}", "B": "\u{212C}", "C": "\u{1D49E}", "D": "\u{1D49F}", "E": "\u{2130}", "F": "\u{2131}", "G": "\u{1D4A2}", "H": "\u{210B}", "I": "\u{2110}", "J": "\u{1D4A5}", "K": "\u{1D4A6}", "L": "\u{2112}", "M": "\u{2133}", "N": "\u{1D4A9}", "O": "\u{1D4AA}", "P": "\u{1D4AB}", "Q": "\u{1D4AC}", "R": "\u{211B}", "S": "\u{1D4AE}", "T": "\u{1D4AF}", "U": "\u{1D4B0}", "V": "\u{1D4B1}", "W": "\u{1D4B2}", "X": "\u{1D4B3}", "Y": "\u{1D4B4}", "Z": "\u{1D4B5}" };
  const MATH_BB = { "A": "\u{1D538}", "B": "\u{1D539}", "C": "\u{2102}", "D": "\u{1D53B}", "E": "\u{1D53C}", "F": "\u{1D53D}", "G": "\u{1D53E}", "H": "\u{210D}", "I": "\u{1D540}", "J": "\u{1D541}", "K": "\u{1D542}", "L": "\u{1D543}", "M": "\u{1D544}", "N": "\u{2115}", "O": "\u{1D546}", "P": "\u{2119}", "Q": "\u{211A}", "R": "\u{211D}", "S": "\u{1D54A}", "T": "\u{1D54B}", "U": "\u{1D54C}", "V": "\u{1D54D}", "W": "\u{1D54E}", "X": "\u{1D54F}", "Y": "\u{1D550}", "Z": "\u{2124}" };

  function mapAlphabet(text, table) {
    let out = "";
    for (const ch of text) {
      out += table[ch] || ch;
    }
    return out;
  }

  function preserveEdgeSpaces(s) {
    return s
      .replace(/^ +/, (m) => "\u00A0".repeat(m.length))
      .replace(/ +$/, (m) => "\u00A0".repeat(m.length));
  }

  function tokenizeTex(src) {
    const tokens = [];
    let i = 0;
    while (i < src.length) {
      const ch = src[i];
      if (/\s/.test(ch)) {
        i++;
        continue;
      }
      if (ch === "{") {
        tokens.push({ type: "lbrace" });
        i++;
        continue;
      }
      if (ch === "}") {
        tokens.push({ type: "rbrace" });
        i++;
        continue;
      }
      if (ch === "^" || ch === "_") {
        tokens.push({ type: "script", val: ch });
        i++;
        continue;
      }
      if (ch === ":" && src[i + 1] === "=") {
        tokens.push({ type: "op", val: ":=" });
        i += 2;
        continue;
      }
      if (ch === ":" && src[i + 1] === ":") {
        tokens.push({ type: "op", val: "::" });
        i += 2;
        continue;
      }
      if (ch === "\\") {
        if (i + 1 >= src.length) {
          i++;
          continue;
        }
        const next = src[i + 1];
        if (next === "{" || next === "}") {
          tokens.push({ type: "op", val: next });
          i += 2;
          continue;
        }
        if (next === "|") {
          tokens.push({ type: "op", val: "‖" });
          i += 2;
          continue;
        }
        if (TEX_SPACES[next]) {
          tokens.push({ type: "space", width: TEX_SPACES[next] });
          i += 2;
          continue;
        }
        if (/[a-zA-Z]/.test(next)) {
          let j = i + 1;
          while (j < src.length && /[a-zA-Z]/.test(src[j])) j++;
          const cmd = src.slice(i + 1, j);
          i = j;

          if (cmd === "osub") {
            tokens.push({ type: "osub" });
            continue;
          }
          if (TEX_SPACES[cmd]) {
            tokens.push({ type: "space", width: TEX_SPACES[cmd] });
            continue;
          }
          if (SIZE_MODIFIERS.has(cmd)) {
            continue;
          }
          if (cmd === "text" || cmd === "textrm" || cmd === "mathrm" || cmd === "operatorname" || cmd === "mathsf" || cmd === "mathcal" || cmd === "mathbb" || cmd === "mathbf") {
            while (i < src.length && /\s/.test(src[i])) i++;
            const grp = readBalanced(src, i, "{", "}");
            if (grp) {
              tokens.push({ type: cmd === "text" || cmd === "textrm" ? "text" : "font", cmd, val: grp.content });
              i = grp.end;
            } else {
              tokens.push({ type: "unknown", val: "\\" + cmd });
            }
            continue;
          }
          if (cmd === "not") {
            while (i < src.length && /\s/.test(src[i])) i++;
            if (src[i] === "\\") {
              let k = i + 1;
              while (k < src.length && /[a-zA-Z]/.test(src[k])) k++;
              const target = src.slice(i + 1, k);
              if (NOT_COMBO[target]) {
                tokens.push({ type: "op", val: NOT_COMBO[target] });
                i = k;
                continue;
              }
            } else if (NOT_COMBO[src[i]]) {
              tokens.push({ type: "op", val: NOT_COMBO[src[i]] });
              i++;
              continue;
            }
            tokens.push({ type: "op", val: "¬" });
            continue;
          }
          if (
            cmd === "frac" || cmd === "dfrac" || cmd === "tfrac" || cmd === "sqrt" ||
            cmd === "vec" || cmd === "tilde" || cmd === "widetilde" ||
            cmd === "bar" || cmd === "overline" || cmd === "underline" ||
            cmd === "hat" || cmd === "widehat" || cmd === "dot" || cmd === "ddot"
          ) {
            tokens.push({ type: "macro", cmd });
            continue;
          }
          if (OPERATOR_WORDS.has(cmd)) {
            tokens.push({ type: "ident", val: cmd, upright: true });
            continue;
          }
          if (TEX_SYMBOLS[cmd]) {
            tokens.push({
              type: IDENT_SYMBOLS.has(cmd) ? "ident" : "op",
              val: TEX_SYMBOLS[cmd],
              upright: IDENT_SYMBOLS.has(cmd)
            });
            continue;
          }
          tokens.push({ type: "unknown", val: "\\" + cmd });
          continue;
        }
        tokens.push({ type: "op", val: next });
        i += 2;
        continue;
      }
      if (/[0-9]/.test(ch)) {
        let j = i;
        while (j < src.length && /[0-9]/.test(src[j])) j++;
        tokens.push({ type: "num", val: src.slice(i, j) });
        i = j;
        continue;
      }
      if (/[a-zA-Z]/.test(ch)) {
        tokens.push({ type: "ident", val: ch });
        i++;
        continue;
      }
      tokens.push({ type: "op", val: ch });
      i++;
    }
    return tokens;
  }

  function texToMathMLInner(tex, mathOpts) {
    const showOsub = Boolean(mathOpts && mathOpts.showOsub);
    const tokens = tokenizeTex(tex);
    let pos = 0;

    function parseSequence(stopOnRbrace) {
      const items = [];
      while (pos < tokens.length) {
        if (stopOnRbrace && tokens[pos].type === "rbrace") {
          pos++;
          break;
        }
        const part = parseScripted();
        if (part) items.push(part);
      }
      if (items.length === 0) return "<mrow></mrow>";
      return items.length === 1 ? items[0] : `<mrow>${items.join("")}</mrow>`;
    }

    function parseScripted() {
      let base = parseAtom();
      let sub = null;
      let sup = null;
      while (pos < tokens.length && (tokens[pos].type === "script" || tokens[pos].type === "osub")) {
        const t = tokens[pos++];
        const arg = parseAtom();
        if (t.type === "osub") {
          if (showOsub) sub = arg;
        } else if (t.val === "_") {
          sub = arg;
        } else {
          sup = arg;
        }
      }
      if (sub !== null && sup !== null) return `<msubsup>${base}${sub}${sup}</msubsup>`;
      if (sub !== null) return `<msub>${base}${sub}</msub>`;
      if (sup !== null) return `<msup>${base}${sup}</msup>`;
      return base;
    }

    function parseAtom() {
      if (pos >= tokens.length) return "<mrow></mrow>";
      const idx = pos;
      const t = tokens[pos++];

      if (t.type === "lbrace") return parseSequence(true);
      if (t.type === "rbrace") return "";
      if (t.type === "osub") {
        const arg = parseAtom();
        return showOsub ? arg : "";
      }
      if (t.type === "space") return `<mspace width="${t.width}"/>`;
      if (t.type === "num") return `<mn>${escHtml(t.val)}</mn>`;
      if (t.type === "ident") {
        return t.upright
          ? `<mi mathvariant="normal">${escHtml(t.val)}</mi>`
          : `<mi>${escHtml(t.val)}</mi>`;
      }
      if (t.type === "op") {
        let extra = "";
        if (t.val === ".") extra = ' lspace="0.06em" rspace="0.06em"';
        else if (t.val === "::") extra = ' lspace="0.22em" rspace="0.22em"';
        else if (t.val === "!") {
          const prev = idx > 0 ? tokens[idx - 1] : null;
          extra = (prev && prev.type === "op" && prev.val === "∃")
            ? ' lspace="0em" rspace="0.16em"'
            : ' lspace="0em" rspace="0em"';
        }
        else if (t.val === "⟺" || t.val === "⟹" || t.val === "⟸" || t.val === "⟷" || t.val === "⟶" || t.val === "⟵") {
          extra = ' stretchy="false"';
        }
        return `<mo${extra}>${escHtml(t.val)}</mo>`;
      }
      if (t.type === "text") {
        return `<mtext>${escHtml(preserveEdgeSpaces(t.val))}</mtext>`;
      }
      if (t.type === "font") {
        if (t.cmd === "mathcal") return `<mi mathvariant="normal">${escHtml(mapAlphabet(t.val, MATH_CAL))}</mi>`;
        if (t.cmd === "mathbb") return `<mi mathvariant="normal">${escHtml(mapAlphabet(t.val, MATH_BB))}</mi>`;
        if (t.cmd === "mathrm" || t.cmd === "operatorname" || t.cmd === "mathsf") return `<mi mathvariant="normal">${escHtml(t.val)}</mi>`;
        if (t.cmd === "mathbf") return `<mi style="font-weight:700" mathvariant="normal">${escHtml(t.val)}</mi>`;
        return `<mi>${escHtml(t.val)}</mi>`;
      }
      if (t.type === "macro") {
        if (t.cmd === "frac" || t.cmd === "dfrac" || t.cmd === "tfrac") {
          const num = parseAtom();
          const den = parseAtom();
          if (t.cmd === "dfrac") {
            return `<mfrac><mrow displaystyle="true">${num}</mrow><mrow displaystyle="true">${den}</mrow></mfrac>`;
          }
          return `<mfrac>${num}${den}</mfrac>`;
        }
        if (t.cmd === "sqrt") return `<msqrt>${parseAtom()}</msqrt>`;
        if (t.cmd === "vec") return `<mover accent="true">${parseAtom()}<mo>→</mo></mover>`;
        if (t.cmd === "tilde" || t.cmd === "widetilde") return `<mover accent="true">${parseAtom()}<mo>~</mo></mover>`;
        if (t.cmd === "bar") return `<mover accent="true">${parseAtom()}<mo stretchy="false">¯</mo></mover>`;
        if (t.cmd === "overline") return `<mrow class="mml-overline">${parseAtom()}</mrow>`;
        if (t.cmd === "hat" || t.cmd === "widehat") return `<mover accent="true">${parseAtom()}<mo>^</mo></mover>`;
        if (t.cmd === "dot") return `<mover accent="true">${parseAtom()}<mo>˙</mo></mover>`;
        if (t.cmd === "ddot") return `<mover accent="true">${parseAtom()}<mo>¨</mo></mover>`;
        if (t.cmd === "underline") return `<munder accentunder="true">${parseAtom()}<mo>_</mo></munder>`;
      }
      return `<mtext class="mml-unknown">${escHtml(t.val || "")}</mtext>`;
    }

    return parseSequence(false);
  }

  function renderMath(tex, displayMode, mathOpts) {
    const inner = texToMathMLInner(tex.trim(), mathOpts);
    const disp = displayMode ? ' display="block"' : "";
    return `<math xmlns="http://www.w3.org/1998/Math/MathML"${disp}>${inner}</math>`;
  }

  /* Dedicated \infer[label]{premise}{conclusion} & \inferdouble[label]{top}{bottom} Display Renderer */
  function parseInferBlocks(tex) {
    const rules = [];
    let i = 0;
    while (i < tex.length) {
      while (i < tex.length && /\s/.test(tex[i])) i++;
      if (i >= tex.length) break;
      const spMatch = tex.slice(i).match(/^\\(?:qquad|quad)(?![a-zA-Z])|^\\[;:, ]/);
      if (spMatch) {
        i += spMatch[0].length;
        continue;
      }
      const isDouble = tex.startsWith("\\inferdouble", i) && !/[a-zA-Z]/.test(tex[i + 12] || "");
      const isSingle = !isDouble && tex.startsWith("\\infer", i) && !/[a-zA-Z]/.test(tex[i + 6] || "");
      if (isDouble || isSingle) {
        i += isDouble ? 12 : 6;
        while (i < tex.length && /\s/.test(tex[i])) i++;
        let label = null;
        if (tex[i] === "[") {
          const opt = readBalanced(tex, i, "[", "]");
          if (!opt) return null;
          label = opt.content.trim();
          i = opt.end;
          while (i < tex.length && /\s/.test(tex[i])) i++;
        }
        const prem = readBalanced(tex, i, "{", "}");
        if (!prem) return null;
        i = prem.end;
        while (i < tex.length && /\s/.test(tex[i])) i++;
        const conc = readBalanced(tex, i, "{", "}");
        if (!conc) return null;
        i = conc.end;
        rules.push({ double: isDouble, label, prem: prem.content.trim(), conc: conc.content.trim() });
        continue;
      }
      return null;
    }
    return rules.length > 0 ? rules : null;
  }

  function renderDisplayMath(tex, mathOpts) {
    const trimmed = tex.trim();
    if (trimmed.includes("\\infer")) {
      const rules = parseInferBlocks(trimmed);
      if (rules) {
        const html = rules.map((r) => {
          const labelHtml = r.label ? `<span class="infer-label">${escHtml(r.label)}</span>` : "";
          if (r.double) {
            return `<span class="infer-wrap"><span class="infer-rule infer-double"><span class="infer-prem">${renderMath(r.prem, false, mathOpts)}</span><span class="infer-double-bar" aria-hidden="true"></span><span class="infer-conc">${renderMath(r.conc, false, mathOpts)}</span></span>${labelHtml}</span>`;
          }
          return `<span class="infer-wrap"><span class="infer-rule"><span class="infer-prem">${renderMath(r.prem, false, mathOpts)}</span><span class="infer-conc">${renderMath(r.conc, false, mathOpts)}</span></span>${labelHtml}</span>`;
        }).join("");
        return `<div class="infer-row">${html}</div>`;
      }
    }
    return `<div class="math-display">${renderMath(trimmed, true, mathOpts)}</div>`;
  }

  /* ------------------------------------------------------------------------
     4. DSL Block Parser (Supports `lemma`, `demo` + Indented List Continuations)
     ------------------------------------------------------------------------ */
  const DIV_OPEN_RE = /^:::(axiom|rule|def|sugar|derived|lemma|theorem|meta|proof|demo)\s*(?:\{(.*)\})?\s*$/;
  const DIV_ANY_RE = /^:::(axiom|rule|def|sugar|derived|lemma|theorem|meta|proof|demo)\b/;

  function parseAttrs(attrStr) {
    const res = { id: null, name: null, uses: [], proves: [], shader: null, preview: null };
    if (!attrStr) return res;
    const idM = attrStr.match(/#([A-Za-z0-9._-]+)/);
    if (idM) res.id = idM[1];
    const nameM = attrStr.match(/name="((?:\\"|[^"])*)"/);
    if (nameM) res.name = nameM[1].replace(/\\"/g, '"');
    const usesM = attrStr.match(/uses="([^"]*)"/);
    if (usesM) {
      res.uses = usesM[1].split(",").map((s) => s.trim()).filter(Boolean);
    }
    const provesM = attrStr.match(/proves="([^"]*)"/);
    if (provesM) {
      res.proves = provesM[1].split(",").map((s) => s.trim()).filter(Boolean);
    }
    const shaderM = attrStr.match(/shader="([^"]*)"/);
    if (shaderM) res.shader = shaderM[1].trim();
    const previewM = attrStr.match(/preview="([^"]*)"/);
    if (previewM) res.preview = previewM[1].trim();
    return res;
  }

  function parseCalcLines(raw) {
    const lines = raw.split(/\r?\n/);
    const steps = [];
    let currentHint = null;

    function flushHint() {
      if (currentHint) {
        steps.push(currentHint);
        currentHint = null;
      }
    }

    for (const rawLine of lines) {
      const line = rawLine.trimEnd();
      if (!line.trim()) continue;

      const contM = line.match(/^\s*\|\s?(.*)$/);
      if (contM && currentHint) {
        currentHint.lines.push(contM[1].trim());
        continue;
      }

      const stepM = line.match(/^\s*(<=>|=>|<=|=|\\sqsubseteq|\\sqsupseteq|\\subseteq|\\supseteq|\\preceq|\\succeq|\\equiv|\\leq|\\le|\\geq|\\ge|\\approx|\\simeq|<|>)\s*\|\s?(.*)$/);
      if (stepM) {
        flushHint();
        currentHint = {
          type: "step",
          op: stepM[1],
          lines: [stepM[2].trim()]
        };
        continue;
      }

      flushHint();
      let expr = line.trim();
      let endnote = null;
      const dashIdx = expr.indexOf(" -- ");
      if (dashIdx !== -1) {
        endnote = expr.slice(dashIdx + 4).trim();
        expr = expr.slice(0, dashIdx).trim();
      }
      steps.push({ type: "expr", expr, endnote });
    }
    flushHint();
    return steps;
  }

  function parseBlocks(markdown, ctx) {
    const lines = markdown.split(/\r?\n/);
    const nodes = [];
    let i = 0;

    while (i < lines.length) {
      const line = lines[i];
      if (!line.trim()) {
        i++;
        continue;
      }
      if (/^---+\s*$/.test(line)) {
        nodes.push({ type: "hr" });
        i++;
        continue;
      }
      const hM = line.match(/^(#{1,4})\s+(.*)$/);
      if (hM) {
        const level = hM[1].length;
        const text = hM[2].trim();
        if (level === 2) {
          const secM = text.match(/^([A-Z]\d+\.\d+|\d+\.\d+)/);
          if (secM && ctx) ctx.currentSec = secM[1];
        }
        nodes.push({ type: "heading", level, text });
        i++;
        continue;
      }
      const divM = line.match(DIV_OPEN_RE);
      if (divM) {
        const kind = divM[1];
        const attrs = parseAttrs(divM[2] || "");
        const bodyLines = [];
        i++;
        let depth = 1;
        while (i < lines.length) {
          if (DIV_ANY_RE.test(lines[i])) {
            depth++;
          } else if (/^:::\s*$/.test(lines[i])) {
            depth--;
            if (depth === 0) {
              i++;
              break;
            }
          }
          bodyLines.push(lines[i]);
          i++;
        }
        const rawBody = bodyLines.join("\n");
        const children = parseBlocks(rawBody, ctx);
        const nodeType = kind === "proof" ? "proof" : (kind === "demo" ? "demo" : "decl");
        nodes.push({
          type: nodeType,
          kind,
          id: attrs.id,
          name: attrs.name,
          uses: attrs.uses,
          proves: attrs.proves,
          shader: attrs.shader,
          preview: attrs.preview,
          sec: ctx ? ctx.currentSec : "",
          rawBody,
          children
        });
        continue;
      }
      const fenceM = line.match(/^```([A-Za-z0-9_-]*)\s*$/);
      if (fenceM) {
        const lang = fenceM[1].trim();
        const codeLines = [];
        i++;
        while (i < lines.length && !/^```\s*$/.test(lines[i])) {
          codeLines.push(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        const rawCode = codeLines.join("\n");
        if (lang === "calc") {
          nodes.push({ type: "calc", raw: rawCode, items: parseCalcLines(rawCode) });
        } else {
          nodes.push({ type: "code", lang, raw: rawCode });
        }
        continue;
      }
      if (/^\s*\$\$/.test(line)) {
        const trimmed = line.trim();
        if (trimmed.length > 4 && trimmed.endsWith("$$")) {
          nodes.push({ type: "math", tex: trimmed.slice(2, -2).trim() });
          i++;
          continue;
        }
        const mathLines = [trimmed.slice(2)];
        i++;
        while (i < lines.length) {
          const cur = lines[i].trim();
          if (cur.endsWith("$$")) {
            mathLines.push(cur.slice(0, -2));
            i++;
            break;
          }
          mathLines.push(lines[i]);
          i++;
        }
        nodes.push({ type: "math", tex: mathLines.join("\n").trim() });
        continue;
      }
      if (/^\s*>\s?/.test(line)) {
        const qLines = [];
        while (i < lines.length && /^\s*>\s?/.test(lines[i])) {
          qLines.push(lines[i].replace(/^\s*>\s?/, ""));
          i++;
        }
        const rawQ = qLines.join("\n");
        nodes.push({ type: "blockquote", raw: rawQ, children: parseBlocks(rawQ, ctx) });
        continue;
      }
      if (line.trim().startsWith("|") && i + 1 < lines.length && /^\s*\|[\s:|-]+\|\s*$/.test(lines[i + 1])) {
        const header = splitTableRow(line);
        const aligns = splitTableRow(lines[i + 1]).map((cell) => {
          const c = cell.trim();
          if (c.startsWith(":") && c.endsWith(":")) return "center";
          if (c.endsWith(":")) return "right";
          return "left";
        });
        i += 2;
        const rows = [];
        while (i < lines.length && lines[i].trim().startsWith("|")) {
          rows.push(splitTableRow(lines[i]));
          i++;
        }
        nodes.push({ type: "table", header, aligns, rows });
        continue;
      }
      if (/^(\s*)([-*]|\d+\.)\s+/.test(line)) {
        const listRes = parseList(lines, i);
        nodes.push(listRes.node);
        i = listRes.nextIndex;
        continue;
      }
      const imgM = line.match(/^\s*!\[([^\]]*)\]\(([^)\s]+)\)\s*$/);
      if (imgM) {
        nodes.push({ type: "figure", alt: imgM[1].trim(), src: imgM[2].trim() });
        i++;
        continue;
      }
      const pLines = [];
      while (i < lines.length) {
        const cur = lines[i];
        if (
          !cur.trim() ||
          /^---+\s*$/.test(cur) ||
          /^(#{1,4})\s+/.test(cur) ||
          DIV_ANY_RE.test(cur) ||
          /^:::\s*$/.test(cur) ||
          /^```/.test(cur) ||
          /^\s*\$\$/.test(cur) ||
          /^\s*>\s?/.test(cur) ||
          /^(\s*)([-*]|\d+\.)\s+/.test(cur) ||
          /^\s*!\[([^\]]*)\]\(([^)\s]+)\)\s*$/.test(cur) ||
          (cur.trim().startsWith("|") && i + 1 < lines.length && /^\s*\|[\s:|-]+\|\s*$/.test(lines[i + 1]))
        ) {
          break;
        }
        pLines.push(cur.trim());
        i++;
      }
      if (pLines.length > 0) {
        nodes.push({ type: "para", text: pLines.join("\n") });
      }
    }
    return nodes;
  }

  function splitTableRow(line) {
    const trimmed = line.trim().replace(/^\|/, "").replace(/\|$/, "");
    const cells = [];
    let cur = "";
    let inMath = false;
    for (let i = 0; i < trimmed.length; i++) {
      const ch = trimmed[i];
      if (ch === "\\" && i + 1 < trimmed.length) {
        cur += ch + trimmed[i + 1];
        i++;
        continue;
      }
      if (ch === "$") {
        inMath = !inMath;
        cur += ch;
        continue;
      }
      if (ch === "|" && !inMath) {
        cells.push(cur.trim());
        cur = "";
        continue;
      }
      cur += ch;
    }
    cells.push(cur.trim());
    return cells;
  }

  function parseList(lines, startIdx) {
    const firstM = lines[startIdx].match(/^(\s*)([-*]|\d+\.)\s+(.*)$/);
    const baseIndent = firstM[1].length;
    const ordered = /\d+\./.test(firstM[2]);
    const items = [];
    let i = startIdx;

    while (i < lines.length) {
      const line = lines[i];
      if (!line.trim()) break;
      const m = line.match(/^(\s*)([-*]|\d+\.)\s+(.*)$/);
      if (m) {
        const indent = m[1].length;
        if (indent < baseIndent) break;
        if (indent > baseIndent) {
          if (items.length > 0) {
            const sub = parseList(lines, i);
            items[items.length - 1].extras.push({ type: "list", node: sub.node });
            i = sub.nextIndex;
            continue;
          }
          break;
        }
        const itemOrdered = /\d+\./.test(m[2]);
        if (itemOrdered !== ordered) break;
        items.push({ text: m[3].trim(), extras: [] });
        i++;
        continue;
      }

      const leadSpaces = line.match(/^(\s*)/)[1].length;
      if (items.length > 0 && leadSpaces > baseIndent) {
        const trimmed = line.trim();
        if (trimmed.startsWith("$$")) {
          if (trimmed.length > 4 && trimmed.endsWith("$$")) {
            items[items.length - 1].extras.push({ type: "math", tex: trimmed.slice(2, -2).trim() });
            i++;
            continue;
          }
          const mathLines = [trimmed.slice(2)];
          i++;
          while (i < lines.length) {
            const cur = lines[i].trim();
            if (cur.endsWith("$$")) {
              mathLines.push(cur.slice(0, -2));
              i++;
              break;
            }
            mathLines.push(lines[i]);
            i++;
          }
          items[items.length - 1].extras.push({ type: "math", tex: mathLines.join("\n").trim() });
          continue;
        }
        items[items.length - 1].extras.push({ type: "cont", text: trimmed });
        i++;
        continue;
      }
      break;
    }
    return { node: { type: "list", ordered, items }, nextIndex: i };
  }

  /* ------------------------------------------------------------------------
     5. Reference Scanner (@ID / @ref:ID with Balanced Brackets)
     ------------------------------------------------------------------------ */
  const REF_PREFIX_RE = /^@(ref:)?([A-Z][A-Za-z0-9]*\.[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*)/;

  function scanRefsInText(text, onRef) {
    let i = 0;
    while (i < text.length) {
      if (text[i] === "$") {
        if (text[i + 1] === "$") {
          const end = text.indexOf("$$", i + 2);
          i = end === -1 ? text.length : end + 2;
        } else {
          let j = i + 1;
          while (j < text.length && text[j] !== "$") {
            if (text[j] === "\\") j++;
            j++;
          }
          i = j + 1;
        }
        continue;
      }
      if (text[i] === "`") {
        const end = text.indexOf("`", i + 1);
        i = end === -1 ? text.length : end + 1;
        continue;
      }
      if (text[i] === "@") {
        const m = text.slice(i).match(REF_PREFIX_RE);
        if (m) {
          const isNonDep = Boolean(m[1]);
          const id = m[2];
          let pos = i + m[0].length;
          let overrideLabel = null;
          let note = null;
          for (let pass = 0; pass < 2; pass++) {
            if (text[pos] === "{") {
              const b = readBalanced(text, pos, "{", "}");
              if (b) {
                overrideLabel = b.content;
                pos = b.end;
              }
            } else if (text[pos] === "[") {
              const b = readBalanced(text, pos, "[", "]");
              if (b) {
                note = b.content;
                pos = b.end;
              }
            }
          }
          onRef({ id, isNonDep, overrideLabel, note, start: i, end: pos });
          i = pos;
          continue;
        }
      }
      i++;
    }
  }

  /* ------------------------------------------------------------------------
     6. Global Cross-Chapter DAG Static Analyzer
     ------------------------------------------------------------------------ */
  function analyzeGlobalDAG(chapters, externalRegistry, langPack) {
    const registry = new Map();
    const order = [];
    const extMap = new Map();
    const duplicateIds = [];

    if (externalRegistry && typeof externalRegistry === "object") {
      for (const [id, info] of Object.entries(externalRegistry)) {
        extMap.set(id, Object.assign({}, info, { id, external: true, deps: info.deps || [], usedBy: [], proves: info.proves || [], provedBy: [] }));
      }
    }

    // Pass 1: Register all declarations across all chapters in registration order
    for (const ch of chapters) {
      let lastDecl = null;
      for (const node of ch.ast) {
        if (node.type === "decl" && node.id) {
          if (registry.has(node.id)) {
            const existing = registry.get(node.id);
            duplicateIds.push({
              id: node.id,
              firstChapter: existing.chapterLabel || existing.chapterId,
              secondChapter: ch.label || ch.id
            });
            lastDecl = null;
            continue;
          }
          const entry = {
            id: node.id,
            kind: node.kind,
            name: node.name || node.id,
            sec: node.sec || "",
            chapterId: ch.id,
            chapterLabel: ch.label || ch.id,
            orderIndex: order.length,
            node,
            proofNode: null,
            deps: new Set(),
            usedBy: new Set(),
            proves: new Set(),
            provedBy: new Set(),
            external: false
          };
          registry.set(node.id, entry);
          order.push(entry);
          lastDecl = entry;
        } else if (node.type === "proof" && lastDecl) {
          lastDecl.proofNode = node;
          node.ownerId = lastDecl.id;
          lastDecl = null;
        } else {
          lastDecl = null;
        }
      }
    }

    const undefinedRefs = [];
    const forwardRefs = [];
    const cycles = [];
    const previewRefs = [];
    const provesLinks = [];
    const seenUndef = new Set();
    const seenForward = new Set();
    const seenSelfCycle = new Set();
    const seenPreview = new Set();
    const seenProves = new Set();

    function lookup(id) {
      return registry.get(id) || extMap.get(id) || null;
    }

    function recordDep(target, refId, sourceKind) {
      const targetInfo = lookup(refId);
      if (!targetInfo) {
        const key = `${target.id}|${sourceKind}|${refId}`;
        if (!seenUndef.has(key)) {
          seenUndef.add(key);
          undefinedRefs.push({ where: `${target.id} (${langPack.sourceKinds[sourceKind]})`, id: refId });
        }
        return;
      }
      if (refId === target.id) {
        if (sourceKind === "proof" && !seenSelfCycle.has(target.id)) {
          seenSelfCycle.add(target.id);
          cycles.push(langPack.dagSelfCycle(target.id));
        }
        return;
      }
      target.deps.add(refId);
      if (!targetInfo.external) {
        targetInfo.usedBy.add(target.id);
        if (targetInfo.orderIndex > target.orderIndex) {
          const fkey = `${target.id}|${refId}|${sourceKind}`;
          if (!seenForward.has(fkey)) {
            seenForward.add(fkey);
            forwardRefs.push({ from: target.id, to: refId, sourceKind });
          }
        }
      }
    }

    function recordProves(proofEntry, specId) {
      const specInfo = lookup(specId);
      if (!specInfo) {
        const key = `${proofEntry.id}|proves|${specId}`;
        if (!seenUndef.has(key)) {
          seenUndef.add(key);
          undefinedRefs.push({ where: `${proofEntry.id} (${langPack.sourceKinds.proves})`, id: specId });
        }
        return;
      }
      if (specId === proofEntry.id) {
        const selfKey = `proves|${proofEntry.id}`;
        if (!seenSelfCycle.has(selfKey)) {
          seenSelfCycle.add(selfKey);
          cycles.push(langPack.dagSelfProves(proofEntry.id));
        }
        return;
      }
      proofEntry.proves.add(specId);
      if (!specInfo.external) {
        specInfo.provedBy.add(proofEntry.id);
        const pkey = `${proofEntry.id}|${specId}`;
        if (!seenProves.has(pkey)) {
          seenProves.add(pkey);
          provesLinks.push({ proofId: proofEntry.id, specId });
        }
      }
    }

    function recordNonDepRef(whereLabel, currentOrderCutoff, refId) {
      const targetInfo = lookup(refId);
      if (!targetInfo) {
        const key = `${whereLabel}|${refId}`;
        if (!seenUndef.has(key)) {
          seenUndef.add(key);
          undefinedRefs.push({ where: whereLabel, id: refId });
        }
        return;
      }
      if (!targetInfo.external && targetInfo.orderIndex >= currentOrderCutoff) {
        const pkey = `${whereLabel}|${refId}`;
        if (!seenPreview.has(pkey)) {
          seenPreview.add(pkey);
          previewRefs.push({ where: whereLabel, id: refId });
        }
      }
    }

    function walkStrings(nodeList, cb) {
      for (const n of nodeList) {
        if (n.type === "para" || n.type === "heading") cb(n.text);
        else if (n.type === "figure" && n.alt) cb(n.alt);
        else if (n.type === "blockquote" || n.type === "demo") walkStrings(n.children, cb);
        else if (n.type === "list") {
          const walkItems = (items) => {
            for (const it of items) {
              cb(it.text);
              if (it.extras) {
                for (const ex of it.extras) {
                  if (ex.type === "cont") cb(ex.text);
                  else if (ex.type === "list") walkItems(ex.node.items);
                }
              }
            }
          };
          walkItems(n.items);
        } else if (n.type === "table") {
          n.header.forEach(cb);
          n.rows.forEach((r) => r.forEach(cb));
        } else if (n.type === "calc") {
          for (const item of n.items) {
            if (item.type === "step") item.lines.forEach(cb);
            else if (item.type === "expr" && item.endnote) cb(item.endnote);
          }
        }
      }
    }

    // Pass 2: Scan all references across all chapters in global order
    let seenDeclCount = 0;
    for (const ch of chapters) {
      let curSectionLabel = ch.label || langPack.sourceKinds.body;
      for (const node of ch.ast) {
        if (node.type === "heading") {
          const cleanH = node.text.replace(/\$[^$]*\$/g, "").trim();
          curSectionLabel = cleanH || ch.label || langPack.sourceKinds.body;
          scanRefsInText(node.text, (r) => recordNonDepRef(curSectionLabel, seenDeclCount, r.id));
          continue;
        }
        if (node.type === "decl" && node.id) {
          const entry = registry.get(node.id);
          if (!entry || entry.node !== node) continue;
          seenDeclCount = entry.orderIndex + 1;
          for (const p of (node.proves || [])) recordProves(entry, p);
          for (const u of node.uses) recordDep(entry, u, "decl");
          walkStrings(node.children, (txt) => {
            scanRefsInText(txt, (r) => {
              if (r.isNonDep) recordNonDepRef(entry.id, seenDeclCount, r.id);
              else recordDep(entry, r.id, "decl");
            });
          });
          continue;
        }
        if (node.type === "proof" && node.ownerId) {
          const entry = registry.get(node.ownerId);
          if (!entry) continue;
          for (const p of (node.proves || [])) recordProves(entry, p);
          for (const u of node.uses) recordDep(entry, u, "proof");
          walkStrings(node.children, (txt) => {
            scanRefsInText(txt, (r) => {
              if (r.isNonDep) recordNonDepRef(`${entry.id} (${langPack.sourceKinds.proof})`, seenDeclCount, r.id);
              else recordDep(entry, r.id, "proof");
            });
          });
          continue;
        }
        walkStrings([node], (txt) => {
          scanRefsInText(txt, (r) => recordNonDepRef(curSectionLabel, seenDeclCount, r.id));
        });
      }
    }

    // Pass 3: 3-Color DFS for indirect cycles across both `deps` and `proves` spec↔proof bridges
    if (forwardRefs.length > 0 || provesLinks.length > 0) {
      const color = new Map();
      const nodeStack = [];
      const edgeStack = [];
      const seenCycleKey = new Set();

      function visitEdge(uId, vId, edgeKind) {
        if (!registry.has(vId) || vId === uId) return;
        const c = color.get(vId) || 0;
        if (c === 1) {
          const idx = nodeStack.indexOf(vId);
          const cycleNodes = nodeStack.slice(idx).concat(vId);
          const cycleEdges = edgeStack.slice(idx).concat(edgeKind);
          const minNode = cycleNodes.slice(0, -1).reduce((a, b) => (a < b ? a : b));
          const normIdx = cycleNodes.indexOf(minNode);
          const normNodes = cycleNodes.slice(normIdx, -1).concat(cycleNodes.slice(0, normIdx), minNode);
          const normEdges = cycleEdges.slice(normIdx).concat(cycleEdges.slice(0, normIdx));
          const key = normNodes.map((nd, i) => (i < normEdges.length ? `${nd}|${normEdges[i]}|` : nd)).join("");
          if (!seenCycleKey.has(key)) {
            seenCycleKey.add(key);
            if (cycleEdges.includes("proves")) {
              const pathStr = cycleNodes
                .map((nd, i) => (i === 0 ? nd : (cycleEdges[i - 1] === "proves" ? ` ⇐ ${nd}` : ` → ${nd}`)))
                .join("");
              cycles.push(langPack.dagProvesCycle(pathStr));
            } else {
              cycles.push(langPack.dagIndirectCycle(cycleNodes));
            }
          }
        } else if (c === 0) {
          edgeStack.push(edgeKind);
          dfs(vId);
          edgeStack.pop();
        }
      }

      function dfs(uId) {
        color.set(uId, 1);
        nodeStack.push(uId);
        const entry = registry.get(uId);
        if (entry) {
          for (const vId of entry.deps) visitEdge(uId, vId, "dep");
          for (const pfId of entry.provedBy) visitEdge(uId, pfId, "proves");
        }
        nodeStack.pop();
        color.set(uId, 2);
      }

      for (const entry of order) {
        if ((color.get(entry.id) || 0) === 0) dfs(entry.id);
      }
    }

    let edgeCount = 0;
    for (const e of order) edgeCount += e.deps.size;

    const contentChapterCount = chapters.filter((c) => !(c.meta && c.meta.isCover)).length;
    return {
      chapterCount: contentChapterCount || chapters.length,
      registry,
      extMap,
      order,
      edgeCount,
      provesCount: provesLinks.length,
      duplicateIds,
      undefinedRefs,
      forwardRefs,
      cycles,
      previewRefs,
      errorCount: duplicateIds.length + undefinedRefs.length + forwardRefs.length + cycles.length
    };
  }

  function analyzeDAG(nodesOrChapters, externalRegistry, langPack) {
    const lp = langPack || I18N.ja;
    if (Array.isArray(nodesOrChapters) && nodesOrChapters.length > 0 && nodesOrChapters[0] && Array.isArray(nodesOrChapters[0].ast)) {
      return analyzeGlobalDAG(nodesOrChapters, externalRegistry, lp);
    }
    return analyzeGlobalDAG([{ id: "__default__", label: "", ast: nodesOrChapters || [] }], externalRegistry, lp);
  }

  /* ------------------------------------------------------------------------
     7. Rich Inline & Block Renderer
     ------------------------------------------------------------------------ */
  const CODE_LANG_LABELS = {
    haskell: "Haskell",
    hs: "Haskell",
    wgsl: "WGSL",
    glsl: "GLSL",
    html: "HTML",
    css: "CSS",
    js: "JavaScript",
    javascript: "JavaScript",
    text: "Text",
    bash: "Shell",
    sh: "Shell"
  };

  function formatCodeLang(lang) {
    const key = String(lang || "").trim().toLowerCase();
    if (!key) return "Code";
    return CODE_LANG_LABELS[key] || lang;
  }

  function createRenderer(dag, langPack, renderOpts) {
    const mathOpts = { showOsub: Boolean(renderOpts && renderOpts.showOsub) };

    function lookup(id) {
      return dag.registry.get(id) || dag.extMap.get(id) || null;
    }

    function findClosingEmphasis(str, startIdx, isDouble) {
      let j = startIdx;
      while (j < str.length) {
        if (str[j] === "$" && str[j + 1] !== "$") {
          let k = j + 1;
          while (k < str.length && str[k] !== "$") {
            if (str[k] === "\\") k++;
            k++;
          }
          if (k < str.length) {
            j = k + 1;
            continue;
          }
        }
        if (str[j] === "`") {
          const codeEnd = str.indexOf("`", j + 1);
          if (codeEnd !== -1) {
            j = codeEnd + 1;
            continue;
          }
        }
        if (isDouble) {
          if (str[j] === "*" && str[j + 1] === "*") {
            if (str[j + 2] === "*") {
              j++;
              continue;
            }
            if (j > startIdx) return j;
          }
        } else {
          if (str[j] === "*" && str[j + 1] === "*") {
            j += 2;
            continue;
          }
          if (str[j] === "*" && j > startIdx && str[j - 1] !== " ") {
            return j;
          }
        }
        j++;
      }
      return -1;
    }

    function renderInlineMathAndStyle(str) {
      let out = "";
      let i = 0;
      while (i < str.length) {
        if (str[i] === "$" && str[i + 1] !== "$") {
          let j = i + 1;
          while (j < str.length && str[j] !== "$") {
            if (str[j] === "\\") j++;
            j++;
          }
          if (j < str.length) {
            out += renderMath(str.slice(i + 1, j), false, mathOpts);
            i = j + 1;
            continue;
          }
        }
        if (str[i] === "`") {
          const end = str.indexOf("`", i + 1);
          if (end !== -1) {
            out += `<code>${escHtml(str.slice(i + 1, end))}</code>`;
            i = end + 1;
            continue;
          }
        }
        if (str[i] === "*" && str[i + 1] === "*") {
          const end = findClosingEmphasis(str, i + 2, true);
          if (end !== -1) {
            out += `<strong>${renderRich(str.slice(i + 2, end))}</strong>`;
            i = end + 2;
            continue;
          }
        }
        if (str[i] === "*" && str[i + 1] !== "*" && str[i + 1] !== " ") {
          const end = findClosingEmphasis(str, i + 1, false);
          if (end !== -1) {
            out += `<em>${renderRich(str.slice(i + 1, end))}</em>`;
            i = end + 1;
            continue;
          }
        }
        if (str[i] === "[") {
          const lb = readBalanced(str, i, "[", "]");
          if (lb && str[lb.end] === "(") {
            const url = readBalanced(str, lb.end, "(", ")");
            if (url) {
              const chM = url.content.trim().match(/^#ch=([A-Za-z0-9._-]+)(?:&id=([A-Za-z0-9._-]+))?$/);
              if (chM) {
                const chTarget = chM[1];
                const idTarget = chM[2] ? ` data-ch-anchor="${escHtml(chM[2])}"` : "";
                out += `<span role="button" tabindex="0" class="chapter-link" data-ch-link="${escHtml(chTarget)}"${idTarget}>${renderRich(lb.content)}</span>`;
                i = url.end;
                continue;
              }
            }
          }
        }
        if (str[i] === "@") {
          const m = str.slice(i).match(REF_PREFIX_RE);
          if (m) {
            const id = m[2];
            let pos = i + m[0].length;
            let overrideLabel = null;
            let note = null;
            for (let pass = 0; pass < 2; pass++) {
              if (str[pos] === "{") {
                const b = readBalanced(str, pos, "{", "}");
                if (b) {
                  overrideLabel = b.content;
                  pos = b.end;
                }
              } else if (str[pos] === "[") {
                const b = readBalanced(str, pos, "[", "]");
                if (b) {
                  note = b.content;
                  pos = b.end;
                }
              }
            }
            const info = lookup(id);
            const labelSrc = overrideLabel !== null ? overrideLabel : (info ? info.name : id);
            const cls = info ? "ref-link" : "ref-link ref-missing";
            const noteHtml = note !== null ? `<span class="ref-note">${renderRich(langPack.formatNote(note))}</span>` : "";
            out += `<span role="button" tabindex="0" class="${cls}" data-ref="${escHtml(id)}">${renderInlineMathAndStyle(labelSrc)}</span>${noteHtml}`;
            i = pos;
            continue;
          }
        }
        out += escHtml(str[i]);
        i++;
      }
      return out;
    }

    function renderRich(text) {
      return renderInlineMathAndStyle(text);
    }

    const OP_TO_TEX = {
      "<=>": "\\Leftrightarrow",
      "=>": "\\Rightarrow",
      "<=": "\\Leftarrow",
      "=": "=",
      "<": "<",
      ">": ">",
      "\\sqsubseteq": "\\sqsubseteq",
      "\\sqsupseteq": "\\sqsupseteq",
      "\\subseteq": "\\subseteq",
      "\\supseteq": "\\supseteq",
      "\\preceq": "\\preceq",
      "\\succeq": "\\succeq",
      "\\equiv": "\\equiv",
      "\\le": "\\le",
      "\\leq": "\\leq",
      "\\ge": "\\ge",
      "\\geq": "\\geq",
      "\\approx": "\\approx",
      "\\simeq": "\\simeq"
    };

    function renderCalcGrid(calcNode, stepState) {
      const cells = [];
      let isFirstExprInThisCalc = true;

      for (const item of calcNode.items) {
        if (item.type === "expr") {
          let stepAttr = "";
          if (stepState) {
            if (stepState.started && isFirstExprInThisCalc) {
              stepState.count++;
              stepAttr = ` data-step="${stepState.count}" data-role="expr"`;
            } else if (!stepState.started && isFirstExprInThisCalc) {
              stepState.started = true;
              stepAttr = ` data-step="0" data-role="expr"`;
            } else {
              stepAttr = ` data-step="${stepState.count}" data-role="expr"`;
            }
          }
          isFirstExprInThisCalc = false;
          const endHtml = item.endnote
            ? `<span class="calc-endnote"><span class="calc-endnote-dash">${escHtml(langPack.endnoteDash)}</span><span class="calc-endnote-box"><span class="calc-endnote-body">${renderRich(item.endnote)}</span><span class="calc-endnote-mask" aria-hidden="true">${escHtml(langPack.hintMaskedCue)}</span></span></span>`
            : "";
          cells.push(`<div class="calc-expr"${stepAttr}>${renderMath(item.expr, false, mathOpts)}${endHtml}</div>`);
        } else if (item.type === "step") {
          let opStepAttr = "";
          let hintStepAttr = "";
          if (stepState) {
            stepState.count++;
            opStepAttr = ` data-step="${stepState.count}" data-role="op"`;
            hintStepAttr = ` data-step="${stepState.count}" data-role="hint"`;
          }
          const opTex = OP_TO_TEX[item.op] || item.op;
          const hintLinesHtml = item.lines
            .map((l) => `<span class="calc-hint-line">${renderRich(l)}</span>`)
            .join("");
          cells.push(`<div class="calc-op"${opStepAttr}>${renderMath(opTex, false, mathOpts)}</div>`);
          cells.push(`<div class="calc-hint"${hintStepAttr}><span class="calc-hint-inner"><span class="calc-hint-body">${hintLinesHtml}</span><span class="calc-hint-mask" aria-hidden="true">${escHtml(langPack.hintMaskedCue)}</span></span></div>`);
        }
      }
      return `<div class="calc-block"><div class="calc-grid">${cells.join("")}</div></div>`;
    }

    function renderListNode(listNode, extraAttr) {
      const tag = listNode.ordered ? "ol" : "ul";
      const attr = extraAttr || "";
      const inner = listNode.items.map((it) => {
        const extrasHtml = (it.extras || []).map((ex) => {
          if (ex.type === "list") return renderListNode(ex.node, "");
          if (ex.type === "math") return renderDisplayMath(ex.tex, mathOpts);
          if (ex.type === "cont") return `<div class="li-cont">${renderRich(ex.text)}</div>`;
          return "";
        }).join("");
        return `<li>${renderRich(it.text)}${extrasHtml}</li>`;
      }).join("");
      return `<${tag}${attr}>${inner}</${tag}>`;
    }

    let headingCounter = 0;
    const tocEntries = [];

    function renderNodes(nodeList, stepState, collectToc) {
      return nodeList.map((n) => renderNode(n, stepState, collectToc)).join("\n");
    }

    function renderNode(n, stepState, collectToc) {
      if (n.type === "hr") return "<hr>";
      if (n.type === "heading") {
        const hid = `sec-h-${headingCounter++}`;
        if (collectToc && (n.level === 2 || n.level === 3)) {
          tocEntries.push({ id: hid, level: n.level, text: n.text });
        }
        return `<h${n.level} id="${hid}" data-anchor-key="${hid}">${renderRich(n.text)}</h${n.level}>`;
      }
      if (n.type === "para") {
        let extra = "";
        if (stepState && stepState.started) {
          stepState.count++;
          extra = ` data-step="${stepState.count}" data-role="prose"`;
        }
        return `<p${extra}>${renderRich(n.text)}</p>`;
      }
      if (n.type === "figure") {
        let extra = "";
        if (stepState && stepState.started) {
          stepState.count++;
          extra = ` data-step="${stepState.count}" data-role="prose"`;
        }
        const capHtml = n.alt
          ? `<figcaption class="book-figure-caption">${renderRich(n.alt)}</figcaption>`
          : "";
        return `<figure class="book-figure"${extra}><img class="book-figure-img" src="${escHtml(n.src)}" alt="${escHtml(n.alt)}" loading="lazy" decoding="async">${capHtml}</figure>`;
      }
      if (n.type === "math") {
        let extra = "";
        if (stepState && stepState.started) {
          stepState.count++;
          extra = ` data-step="${stepState.count}" data-role="prose"`;
        }
        const html = renderDisplayMath(n.tex, mathOpts);
        return extra ? `<div${extra}>${html}</div>` : html;
      }
      if (n.type === "blockquote") {
        let extra = "";
        if (stepState && stepState.started) {
          stepState.count++;
          extra = ` data-step="${stepState.count}" data-role="prose"`;
        }
        return `<blockquote${extra}>${renderNodes(n.children, null, false)}</blockquote>`;
      }
      if (n.type === "list") {
        let extra = "";
        if (stepState && stepState.started) {
          stepState.count++;
          extra = ` data-step="${stepState.count}" data-role="prose"`;
        }
        return renderListNode(n, extra);
      }
      if (n.type === "table") {
        let extra = "";
        if (stepState && stepState.started) {
          stepState.count++;
          extra = ` data-step="${stepState.count}" data-role="prose"`;
        }
        const ths = n.header.map((c, idx) => `<th style="text-align:${n.aligns[idx] || "left"}">${renderRich(c)}</th>`).join("");
        const trs = n.rows.map((row) => {
          const tds = row.map((c, idx) => `<td style="text-align:${n.aligns[idx] || "left"}">${renderRich(c)}</td>`).join("");
          return `<tr>${tds}</tr>`;
        }).join("");
        return `<div class="table-wrap"${extra}><table><thead><tr>${ths}</tr></thead><tbody>${trs}</tbody></table></div>`;
      }
      if (n.type === "code") {
        let extra = "";
        if (stepState && stepState.started) {
          stepState.count++;
          extra = ` data-step="${stepState.count}" data-role="prose"`;
        }
        const langKey = (n.lang || "text").toLowerCase();
        const langLabel = formatCodeLang(n.lang);
        return `<div class="code-block" data-lang="${escHtml(langKey)}"${extra}>
  <div class="code-head">
    <span class="code-lang-badge">${escHtml(langLabel)}</span>
    <button type="button" class="pbtn code-copy-btn" data-copy-code="1">${escHtml(langPack.codeCopy)}</button>
  </div>
  <pre class="code-pre"><code>${escHtml(n.raw)}</code></pre>
</div>`;
      }
      if (n.type === "calc") {
        return renderCalcGrid(n, stepState);
      }
      if (n.type === "demo") {
        const demoId = n.id || "DEMO.Untitled";
        const anchorId = `demo-${demoId}`;
        const captionHtml = n.children.length > 0
          ? `<div class="demo-caption">${renderNodes(n.children, null, false)}</div>`
          : "";
        return `<figure class="demo-frame" id="${escHtml(anchorId)}" data-anchor-key="${escHtml(anchorId)}" data-demo-id="${escHtml(demoId)}" data-demo-name="${escHtml(n.name || demoId)}" data-demo-shader="${escHtml(n.shader || "")}" data-demo-preview="${escHtml(n.preview || "")}">
  <div class="demo-head">
    <div class="demo-title-wrap">
      <span class="demo-badge">${escHtml(langPack.demoBadgePreview)}</span>
      <span class="demo-name">${renderRich(n.name || demoId)}</span>
      <span class="stable-id">[${escHtml(demoId)}]</span>
    </div>
    <div class="demo-actions"></div>
  </div>
  <div class="demo-stage"></div>
  <div class="demo-hud step-hidden"></div>
  <div class="demo-fallback-guide step-hidden"></div>
  ${captionHtml}
</figure>`;
      }
      if (n.type === "decl") {
        const badge = langPack.kinds[n.kind] || n.kind;
        const idHtml = n.id ? `<span class="stable-id">[${escHtml(n.id)}]</span>` : "";
        const bodyHtml = renderNodes(n.children, null, false);
        const anchorId = `decl-${n.id || ""}`;
        return `<section class="statement kind-${escHtml(n.kind)}" id="${escHtml(anchorId)}" data-anchor-key="${escHtml(anchorId)}" data-decl-id="${escHtml(n.id || "")}">
  <div class="statement-head">
    <span class="kind-badge">${escHtml(badge)}</span>
    <span class="statement-name">${renderRich(n.name || n.id || "")}</span>
    ${idHtml}
  </div>
  <div class="statement-body">${bodyHtml}</div>
</section>`;
      }
      if (n.type === "proof") {
        const hasCalc = n.children.some((c) => c.type === "calc");
        const localStepState = hasCalc ? { count: 0, started: false } : null;
        const bodyHtml = renderNodes(n.children, localStepState, false);
        const maxStep = localStepState ? localStepState.count : 0;
        const practiceBar = maxStep > 0
          ? `<div class="practice-bar" data-max-step="${maxStep}">
    <button type="button" class="pbtn" data-paction="toggle">${escHtml(langPack.practiceToggle)}</button>
    <button type="button" class="pbtn step-hidden" data-paction="hint">${escHtml(langPack.practiceHint)}</button>
    <button type="button" class="pbtn step-hidden" data-paction="next">${escHtml(langPack.practiceStep)}</button>
    <button type="button" class="pbtn step-hidden" data-paction="all">${escHtml(langPack.practiceAll)}</button>
    <button type="button" class="pbtn step-hidden" data-paction="reset">${escHtml(langPack.practiceReset)}</button>
    <span class="practice-status step-hidden"></span>
  </div>`
          : "";
        return `<div class="proof-block" data-proof-for="${escHtml(n.ownerId || "")}" data-max-step="${maxStep}">
  <div class="proof-head">
    <span class="proof-label">${escHtml(langPack.proofLabel)}</span>
    ${practiceBar}
  </div>
  <div class="proof-body">${bodyHtml}</div>
  <div class="proof-qed" aria-hidden="true">□</div>
</div>`;
      }
      return "";
    }

    return { renderNodes, renderRich, tocEntries };
  }

  /* ------------------------------------------------------------------------
     8. Step Practice Controller (Multi-calc Continuous Steps per Proof)
     ------------------------------------------------------------------------ */
  function attachPracticeControllers(root, langPack) {
    root.querySelectorAll(".proof-block").forEach((proofEl) => {
      const bar = proofEl.querySelector(".practice-bar");
      if (!bar) return;
      const maxStep = parseInt(bar.dataset.maxStep || "0", 10);
      if (maxStep <= 0) return;

      const btnToggle = bar.querySelector('[data-paction="toggle"]');
      const btnHint = bar.querySelector('[data-paction="hint"]');
      const btnNext = bar.querySelector('[data-paction="next"]');
      const btnAll = bar.querySelector('[data-paction="all"]');
      const btnReset = bar.querySelector('[data-paction="reset"]');
      const statusEl = bar.querySelector(".practice-status");

      let active = false;
      let curStep = 0;
      let hintRevealedForNext = false;

      function applyState() {
        const stepEls = proofEl.querySelectorAll("[data-step]");
        proofEl.classList.toggle("practice-active", active);
        if (!active) {
          stepEls.forEach((el) => {
            el.classList.remove("step-hidden");
            el.classList.remove("hint-masked");
          });
          btnToggle.textContent = langPack.practiceToggle;
          btnToggle.classList.remove("active");
          [btnHint, btnNext, btnAll, btnReset, statusEl].forEach((el) => el.classList.add("step-hidden"));
          return;
        }

        btnToggle.textContent = langPack.practiceExit;
        btnToggle.classList.add("active");
        [btnHint, btnNext, btnAll, btnReset, statusEl].forEach((el) => el.classList.remove("step-hidden"));

        const nextStep = curStep + 1;
        const nextHasHint = Boolean(proofEl.querySelector(`[data-step="${nextStep}"][data-role="hint"]`));

        stepEls.forEach((el) => {
          const s = parseInt(el.dataset.step, 10);
          const role = el.dataset.role;
          if (s <= curStep) {
            el.classList.remove("step-hidden", "hint-masked");
          } else if (s === nextStep && hintRevealedForNext && (role === "op" || role === "hint")) {
            el.classList.remove("step-hidden", "hint-masked");
          } else {
            el.classList.add("step-hidden");
            el.classList.remove("hint-masked");
          }
        });

        btnHint.disabled = curStep >= maxStep || !nextHasHint || hintRevealedForNext;
        btnNext.disabled = curStep >= maxStep;
        btnAll.disabled = curStep >= maxStep;
        btnReset.disabled = curStep === 0 && !hintRevealedForNext;
        statusEl.textContent = langPack.practiceCounter(curStep, maxStep);
      }

      btnToggle.addEventListener("click", () => {
        active = !active;
        curStep = 0;
        hintRevealedForNext = false;
        applyState();
      });
      btnHint.addEventListener("click", () => {
        if (!active || curStep >= maxStep) return;
        hintRevealedForNext = true;
        applyState();
      });
      btnNext.addEventListener("click", () => {
        if (!active || curStep >= maxStep) return;
        curStep++;
        hintRevealedForNext = false;
        applyState();
      });
      btnAll.addEventListener("click", () => {
        if (!active) return;
        curStep = maxStep;
        hintRevealedForNext = false;
        applyState();
      });
      btnReset.addEventListener("click", () => {
        if (!active) return;
        curStep = 0;
        hintRevealedForNext = false;
        applyState();
      });
    });
  }

  /* ------------------------------------------------------------------------
     9. Public Mount API (Single-HTML Multi-Chapter + Key Separation + Demo Hook)
     ------------------------------------------------------------------------ */
  function collectChapterCatalog(opts) {
    const order = [];
    const catalog = Object.create(null);

    function ensure(chId) {
      if (!catalog[chId]) {
        catalog[chId] = Object.create(null);
        order.push(chId);
      }
      return catalog[chId];
    }

    for (const chId of chapterOrder) {
      const entry = chapterStore[chId];
      for (const [lang, data] of Object.entries(entry)) {
        if (data && data.text && data.text.trim()) {
          ensure(chId)[lang] = data;
        }
      }
    }

    if (global.BOOK_CHAPTERS && typeof global.BOOK_CHAPTERS === "object") {
      for (const [k, v] of Object.entries(global.BOOK_CHAPTERS)) {
        if (typeof v === "string" || Array.isArray(v)) {
          const code = normalizeLang(k);
          const rec = ensure("__default__");
          if (!rec[code]) {
            rec[code] = { text: Array.isArray(v) ? v.join("\n") : String(v), meta: {} };
          }
        }
      }
    }

    document.querySelectorAll('script[type="text/markdown"][data-lang]').forEach((el) => {
      const code = normalizeLang(el.dataset.lang);
      const chId = el.dataset.chapter || "__default__";
      if (el.textContent && el.textContent.trim()) {
        const rec = ensure(chId);
        if (!rec[code]) rec[code] = { text: el.textContent, meta: {} };
      }
    });
    const singleEl = document.getElementById(opts.sourceId || "chapter-source");
    if (singleEl && singleEl.textContent && singleEl.textContent.trim()) {
      const code = normalizeLang(singleEl.dataset.lang || opts.lang || document.documentElement.lang || "ja");
      const chId = singleEl.dataset.chapter || "__default__";
      const rec = ensure(chId);
      if (!rec[code]) rec[code] = { text: singleEl.textContent, meta: {} };
    }

    const langSet = new Set();
    for (const chId of order) {
      for (const lang of Object.keys(catalog[chId])) langSet.add(lang);
    }
    const availableLangs = ["ja", "en"].filter((c) => langSet.has(c));
    for (const c of langSet) {
      if (!availableLangs.includes(c)) availableLangs.push(c);
    }

    return { order, catalog, availableLangs };
  }

  function resolveExternalRegistry(opts, lang) {
    if (opts.externalRegistry) {
      if (opts.externalRegistry[lang] && typeof opts.externalRegistry[lang] === "object" && !opts.externalRegistry[lang].kind) {
        return opts.externalRegistry[lang];
      }
      return opts.externalRegistry;
    }
    if (registeredRegistries[lang]) return registeredRegistries[lang];
    if (global.BOOK_REGISTRY) {
      if (global.BOOK_REGISTRY[lang] && typeof global.BOOK_REGISTRY[lang] === "object" && !global.BOOK_REGISTRY[lang].kind) {
        return global.BOOK_REGISTRY[lang];
      }
      return global.BOOK_REGISTRY;
    }
    return null;
  }

  function parseUrlState() {
    const res = { ch: null, lang: null, id: null };
    try {
      const q = new URLSearchParams(window.location.search);
      if (q.get("lang")) res.lang = q.get("lang");
      if (q.get("ch")) res.ch = q.get("ch");
      if (q.get("id")) res.id = q.get("id");
    } catch (_) {}
    try {
      const rawHash = (window.location.hash || "").replace(/^#/, "");
      if (rawHash && rawHash.includes("=")) {
        const h = new URLSearchParams(rawHash);
        if (h.get("ch")) res.ch = h.get("ch");
        if (h.get("lang")) res.lang = h.get("lang");
        if (h.get("id")) res.id = h.get("id");
      }
    } catch (_) {}
    return res;
  }

  function copyTextFallback(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text).catch(() => {
        const ta = document.createElement("textarea");
        ta.value = text;
        ta.style.position = "fixed";
        ta.style.opacity = "0";
        document.body.appendChild(ta);
        ta.select();
        try { document.execCommand("copy"); } catch (_) {}
        document.body.removeChild(ta);
      });
    }
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    try { document.execCommand("copy"); } catch (_) {}
    document.body.removeChild(ta);
    return Promise.resolve();
  }

  function mount(options) {
    const opts = options || {};
    const appEl = document.getElementById(opts.targetId || "app");
    if (!appEl) return null;

    const { order: chapterIds, catalog, availableLangs } = collectChapterCatalog(opts);
    if (chapterIds.length === 0 || availableLangs.length === 0) return null;

    const sharedPrefix = String(opts.sharedStoragePrefix || "calc_math");
    const bookPrefix = String(opts.storagePrefix || sharedPrefix);
    const THEME_KEY = sharedPrefix + "_theme";
    const LANG_KEY = sharedPrefix + "_lang";
    const OSUB_KEY = bookPrefix + "_osub";
    const isMultiChapter = chapterIds.length > 1;
    const urlInit = parseUrlState();

    function pickInitialLang() {
      if (urlInit.lang && availableLangs.includes(normalizeLang(urlInit.lang))) {
        return normalizeLang(urlInit.lang);
      }
      if (opts.lang && availableLangs.includes(normalizeLang(opts.lang))) {
        return normalizeLang(opts.lang);
      }
      try {
        const saved = localStorage.getItem(LANG_KEY);
        if (saved && availableLangs.includes(normalizeLang(saved))) return normalizeLang(saved);
      } catch (_) {}
      try {
        const navLang = (navigator.languages && navigator.languages[0]) || navigator.language || "";
        if (navLang) {
          const detected = navLang.toLowerCase().startsWith("ja") ? "ja" : "en";
          if (availableLangs.includes(detected)) return detected;
        }
      } catch (_) {}
      const htmlLang = normalizeLang(document.documentElement.lang || "ja");
      if (availableLangs.includes(htmlLang)) return htmlLang;
      return availableLangs[0];
    }

    function pickDefaultChapter(lang) {
      if (opts.defaultChapter && catalog[opts.defaultChapter] && catalog[opts.defaultChapter][lang]) {
        return opts.defaultChapter;
      }
      for (const id of chapterIds) {
        if (catalog[id][lang]) return id;
      }
      return chapterIds[0];
    }

    function pickInitialChapter(lang) {
      if (urlInit.ch && catalog[urlInit.ch] && catalog[urlInit.ch][lang]) return urlInit.ch;
      return pickDefaultChapter(lang);
    }

    const langCache = Object.create(null);

    function getLangIndex(lang) {
      if (langCache[lang]) return langCache[lang];
      const langPack = getLangPack(lang);
      const chapters = [];
      const chapterMap = Object.create(null);

      for (const chId of chapterIds) {
        const rec = catalog[chId][lang] || catalog[chId][availableLangs[0]];
        if (!rec) continue;
        const parseCtx = { currentSec: "" };
        const ast = parseBlocks(rec.text, parseCtx);
        const h1 = ast.find((n) => n.type === "heading" && n.level === 1);
        const h1Text = h1 ? h1.text : chId;
        const label = (rec.meta && rec.meta.label) || h1Text;
        const part = (rec.meta && rec.meta.part) || "";
        const hasOsub = /\\osub\b/.test(rec.text);
        const chObj = { id: chId, label, part, h1Text, ast, hasOsub, meta: rec.meta || {} };
        chapters.push(chObj);
        chapterMap[chId] = chObj;
      }

      const extReg = resolveExternalRegistry(opts, lang);
      const dag = analyzeGlobalDAG(chapters, extReg, langPack);
      const index = { lang, langPack, chapters, chapterMap, dag };
      langCache[lang] = index;
      return index;
    }

    let currentLang = pickInitialLang();
    let currentChapterId = pickInitialChapter(currentLang);
    let currentState = null;
    let historyStack = [];
    let drawerIsOpen = false;
    let showIdsOn = false;
    let hideHintsOn = false;
    let showOsubOn = false;
    try {
      showOsubOn = localStorage.getItem(OSUB_KEY) === "1";
    } catch (_) {}
    let suppressHashChange = false;
    let tocSearchQuery = "";

    function texExprToPlain(tex) {
      let s = String(tex || "");
      s = s.replace(/\\osub\s*\{[^}]*\}/g, "");
      s = s.replace(/\\mathcal\s*\{([^}]*)\}/g, (_, g) => mapAlphabet(g, MATH_CAL));
      s = s.replace(/\\mathbb\s*\{([^}]*)\}/g, (_, g) => mapAlphabet(g, MATH_BB));
      s = s.replace(/\\(?:mathrm|operatorname|mathsf|mathbf|text|textrm|textit|bar|overline|hat|widehat|vec|tilde|widetilde|dot|ddot)\s*\{([^}]*)\}/g, "$1");
      s = s.replace(/\\([a-zA-Z]+)/g, (_, cmd) => {
        if (SIZE_MODIFIERS.has(cmd)) return "";
        if (TEX_SYMBOLS[cmd]) return " " + TEX_SYMBOLS[cmd] + " ";
        if (OPERATOR_WORDS.has(cmd)) return cmd;
        return cmd;
      });
      s = s.replace(/\\[,;:! ]/g, " ");
      s = s.replace(/\{\}\s*\^\s*\*/g, "*");
      s = s.replace(/\^\s*\{?\*\}?/g, "*");
      s = s.replace(/[{}]/g, "");
      return s.replace(/\s+/g, " ").trim();
    }

    function texToPlainText(str) {
      return String(str || "")
        .replace(/\$([^$]+)\$/g, (_, inner) => texExprToPlain(inner))
        .replace(/\s+/g, " ")
        .trim();
    }

    function plainSearchText(str) {
      return String(str || "")
        .replace(/\\osub\s*\{[^}]*\}/g, "")
        .replace(/\\(?:mathrm|operatorname|mathsf|mathcal|mathbb|mathbf|text|textrm|bar|overline|hat|widehat|vec|tilde|widetilde|dot|ddot)\s*\{([^}]*)\}/g, "$1")
        .replace(/\\[a-zA-Z]+/g, " ")
        .replace(/[$^{}]/g, "")
        .replace(/\s+/g, " ")
        .trim();
    }

    function buildHashString(chId, lang, declId) {
      const parts = [];
      if (isMultiChapter) parts.push("ch=" + encodeURIComponent(chId));
      if (availableLangs.length > 1) parts.push("lang=" + encodeURIComponent(lang));
      if (declId) parts.push("id=" + encodeURIComponent(declId));
      return parts.length > 0 ? "#" + parts.join("&") : "";
    }

    function syncUrlHash(chId, lang, declId, replaceMode) {
      if (!isMultiChapter && !declId && !(window.location.hash || "").includes("=")) return;
      const nextHash = buildHashString(chId, lang, declId);
      if (!nextHash || window.location.hash === nextHash) return;
      suppressHashChange = true;
      try {
        if (replaceMode && window.history && window.history.replaceState) {
          window.history.replaceState(null, "", nextHash);
        } else {
          window.location.hash = nextHash;
        }
      } catch (_) {
        try { window.location.hash = nextHash; } catch (__) {}
      }
      setTimeout(() => { suppressHashChange = false; }, 0);
    }

    function captureScrollAnchor() {
      const anchors = appEl.querySelectorAll("[data-anchor-key]");
      let best = null;
      const topLine = 84;
      for (const el of anchors) {
        const rect = el.getBoundingClientRect();
        if (rect.top <= topLine + 24) {
          best = { key: el.dataset.anchorKey, offset: rect.top };
        } else {
          if (!best) best = { key: el.dataset.anchorKey, offset: rect.top };
          break;
        }
      }
      return best;
    }

    function restoreScrollAnchor(anchor) {
      if (!anchor) return;
      const key = (typeof CSS !== "undefined" && CSS.escape) ? CSS.escape(anchor.key) : anchor.key;
      const el = appEl.querySelector(`[data-anchor-key="${key}"]`);
      if (!el) return;
      const rect = el.getBoundingClientRect();
      window.scrollBy(0, rect.top - anchor.offset);
    }

    function scrollAndFlashDecl(declId) {
      const target = document.getElementById("decl-" + declId) || document.getElementById("demo-" + declId);
      if (!target) return false;
      target.scrollIntoView({ behavior: "smooth", block: "center" });
      target.classList.remove("flash-target");
      void target.offsetWidth;
      target.classList.add("flash-target");
      setTimeout(() => target.classList.remove("flash-target"), 1600);
      return true;
    }

    function renderView(chapterId, lang, renderOpts) {
      const rOpts = renderOpts || {};
      const prevAnchor = rOpts.preserveContext ? captureScrollAnchor() : null;
      const prevDrawerOpen = rOpts.preserveContext ? drawerIsOpen : (rOpts.keepDrawer ? drawerIsOpen : false);
      const prevHistory = (rOpts.preserveContext || rOpts.keepDrawer) ? historyStack.slice() : [];

      // Release any active WebGPU / rAF resources before replacing DOM
      if (global.Pfr3dDemoHost && typeof global.Pfr3dDemoHost.unmountAll === "function") {
        global.Pfr3dDemoHost.unmountAll();
      }

      currentLang = lang;
      const langIndex = getLangIndex(lang);
      const { langPack, chapters, chapterMap, dag } = langIndex;

      const activeChapter = chapterMap[chapterId] || chapters[0];
      currentChapterId = activeChapter.id;

      document.documentElement.lang = langPack.langCode;
      try { localStorage.setItem(LANG_KEY, langPack.langCode); } catch (_) {}

      const renderer = createRenderer(dag, langPack, { showOsub: showOsubOn });
      const mainHtml = renderer.renderNodes(activeChapter.ast, null, true);
      const tocEntries = renderer.tocEntries;

      const pageTitle = (!isMultiChapter && ((opts.titles && opts.titles[lang]) || opts.title))
        || activeChapter.h1Text
        || activeChapter.label
        || document.title;
      document.title = texToPlainText(pageTitle);

      if (rOpts.updateHash) {
        syncUrlHash(currentChapterId, currentLang, rOpts.jumpDeclId || null, Boolean(rOpts.replaceHash));
      }

      let dagBtnClass = "tool-btn dag-badge dag-ok";
      let dagBtnLabel = dag.previewRefs.length > 0
        ? langPack.dagOkWithPreview(dag.order.length, dag.previewRefs.length)
        : langPack.dagOk(dag.order.length);
      if (dag.errorCount > 0) {
        dagBtnClass = "tool-btn dag-badge dag-err";
        dagBtnLabel = langPack.dagErr(dag.errorCount);
      }

      const langSwitchHtml = availableLangs.length > 1
        ? `<div class="lang-group" role="group" aria-label="Language">${availableLangs.map((code) => {
          const lp = getLangPack(code);
          return `<button type="button" class="lang-btn" data-lang-set="${escHtml(code)}" aria-pressed="${String(code === lang)}">${escHtml(lp.langShort)}</button>`;
        }).join("")}</div>`
        : "";

      const showTocBtn = isMultiChapter || tocEntries.length > 0;
      const tocBtnHtml = showTocBtn
        ? `<button type="button" class="tool-btn" id="btn-open-toc">${escHtml(langPack.tocBtn)}</button>`
        : "";

      const osubBtnHtml = activeChapter.hasOsub
        ? `<button type="button" class="tool-btn" id="btn-toggle-osub" aria-pressed="${String(showOsubOn)}" title="${escHtml(langPack.showOsubTitle)}">${escHtml(langPack.showOsub)}</button>`
        : "";

      appEl.innerHTML = `
<header class="topbar">
  <div class="topbar-left">
    ${tocBtnHtml}
    <div class="topbar-title">${renderer.renderRich(pageTitle)}</div>
  </div>
  <div class="topbar-controls">
    ${langSwitchHtml}
    <div class="theme-group" role="group" aria-label="Theme">
      <button type="button" class="theme-btn" data-theme-set="paper">${escHtml(langPack.themes.paper)}</button>
      <button type="button" class="theme-btn" data-theme-set="sepia">${escHtml(langPack.themes.sepia)}</button>
      <button type="button" class="theme-btn" data-theme-set="ink">${escHtml(langPack.themes.ink)}</button>
    </div>
    ${osubBtnHtml}
    <button type="button" class="tool-btn" id="btn-toggle-hints" aria-pressed="${String(hideHintsOn)}">${escHtml(langPack.hideHints)}</button>
    <button type="button" class="tool-btn" id="btn-toggle-ids" aria-pressed="${String(showIdsOn)}">${escHtml(langPack.showIds)}</button>
    <button type="button" class="${dagBtnClass}" id="btn-open-dag">${escHtml(dagBtnLabel)}</button>
  </div>
</header>
<main class="book-main${activeChapter.meta && activeChapter.meta.isCover ? " is-cover" : ""}" id="book-main">
  ${mainHtml}
</main>
<div class="drawer-backdrop" id="drawer-backdrop"></div>
<aside class="drawer" id="drawer" aria-hidden="true">
  <div class="drawer-head">
    <div class="drawer-head-left">
      <button type="button" class="pbtn step-hidden" id="drawer-back">${escHtml(langPack.drawerBack)}</button>
      <span class="drawer-title" id="drawer-title"></span>
    </div>
    <button type="button" class="pbtn" id="drawer-close">${escHtml(langPack.drawerClose)}</button>
  </div>
  <div class="drawer-body" id="drawer-body"></div>
</aside>`;

      // Restore Theme
      function setTheme(theme) {
        const valid = ["paper", "sepia", "ink"].includes(theme) ? theme : "paper";
        document.documentElement.setAttribute("data-theme", valid);
        try { localStorage.setItem(THEME_KEY, valid); } catch (_) {}
        appEl.querySelectorAll(".theme-btn").forEach((b) => {
          b.setAttribute("aria-pressed", String(b.dataset.themeSet === valid));
        });
      }
      let savedTheme = "paper";
      try { savedTheme = localStorage.getItem(THEME_KEY) || "paper"; } catch (_) {}
      setTheme(savedTheme);
      appEl.querySelectorAll(".theme-btn").forEach((b) => {
        b.addEventListener("click", () => setTheme(b.dataset.themeSet));
      });

      // Language Switcher
      appEl.querySelectorAll(".lang-btn").forEach((b) => {
        b.addEventListener("click", () => {
          const nextLang = b.dataset.langSet;
          if (nextLang && nextLang !== currentLang && availableLangs.includes(nextLang)) {
            renderView(currentChapterId, nextLang, {
              preserveContext: true,
              updateHash: true,
              replaceHash: true
            });
          }
        });
      });

      // Optional Type Subscripts Toggle (Auto-shown only in chapters containing \osub)
      const btnOsub = document.getElementById("btn-toggle-osub");
      if (btnOsub) {
        btnOsub.addEventListener("click", () => {
          showOsubOn = !showOsubOn;
          try { localStorage.setItem(OSUB_KEY, showOsubOn ? "1" : "0"); } catch (_) {}
          renderView(currentChapterId, currentLang, {
            preserveContext: true,
            updateHash: false
          });
        });
      }

      // Global Hide Hints Toggle
      function syncHintA11y() {
        appEl.querySelectorAll(".calc-hint-inner, .calc-endnote").forEach((el) => {
          if (hideHintsOn) {
            el.setAttribute("tabindex", "0");
            el.setAttribute("role", "button");
            el.setAttribute("title", langPack.hintPeekTitle);
          } else {
            el.removeAttribute("tabindex");
            el.removeAttribute("role");
            el.removeAttribute("title");
          }
        });
      }
      document.body.classList.toggle("hide-hints", hideHintsOn);
      syncHintA11y();
      const btnHints = document.getElementById("btn-toggle-hints");
      btnHints.addEventListener("click", () => {
        hideHintsOn = document.body.classList.toggle("hide-hints");
        btnHints.setAttribute("aria-pressed", String(hideHintsOn));
        appEl.querySelectorAll(".is-peeked").forEach((el) => el.classList.remove("is-peeked"));
        syncHintA11y();
      });

      // Show IDs Toggle
      document.body.classList.toggle("show-ids", showIdsOn);
      const btnIds = document.getElementById("btn-toggle-ids");
      btnIds.addEventListener("click", () => {
        showIdsOn = document.body.classList.toggle("show-ids");
        btnIds.setAttribute("aria-pressed", String(showIdsOn));
      });

      // Drawer Elements
      const drawer = document.getElementById("drawer");
      const backdrop = document.getElementById("drawer-backdrop");
      const drawerTitle = document.getElementById("drawer-title");
      const drawerBody = document.getElementById("drawer-body");
      const drawerBack = document.getElementById("drawer-back");
      const drawerClose = document.getElementById("drawer-close");

      function openDrawer() {
        drawerIsOpen = true;
        drawer.classList.add("open");
        backdrop.classList.add("open");
        document.body.classList.add("drawer-open");
        drawer.setAttribute("aria-hidden", "false");
      }

      function closeDrawer() {
        drawerIsOpen = false;
        drawer.classList.remove("open");
        backdrop.classList.remove("open");
        document.body.classList.remove("drawer-open");
        drawer.setAttribute("aria-hidden", "true");
        historyStack = [];
        tocSearchQuery = "";
      }

      function renderDrawerContent(view) {
        drawerBody.scrollTop = 0;
        drawerBack.classList.toggle("step-hidden", historyStack.length <= 1);

        if (view.type === "toc") {
          drawerTitle.textContent = langPack.drawerTitleToc;

          let chaptersHtml = "";
          if (isMultiChapter) {
            const chItems = chapters.map((ch) => {
              const act = ch.id === currentChapterId ? " active" : "";
              const partHtml = ch.part ? `<span class="toc-chapter-part">${escHtml(ch.part)}</span>` : "";
              return `<li class="toc-chapter-item"><button type="button" class="toc-chapter-btn${act}" data-chapter-id="${escHtml(ch.id)}">${partHtml}${renderer.renderRich(ch.label)}</button></li>`;
            }).join("");
            chaptersHtml = `<div class="toc-group-label">${escHtml(langPack.tocChaptersHeading)}</div><ul class="toc-chapters">${chItems}</ul>`;
          }

          let activeHid = tocEntries.length > 0 ? tocEntries[0].id : null;
          for (const item of tocEntries) {
            const el = document.getElementById(item.id);
            if (el && el.getBoundingClientRect().top <= 110) {
              activeHid = item.id;
            }
          }
          const secItemsHtml = tocEntries.map((item) => {
            const act = item.id === activeHid ? " active" : "";
            return `<li class="toc-item toc-h${item.level}"><button type="button" class="toc-link${act}" data-toc-id="${escHtml(item.id)}">${renderer.renderRich(item.text)}</button></li>`;
          }).join("");
          const secHeading = isMultiChapter
            ? `<div class="toc-group-label">${escHtml(langPack.tocSectionsHeading)}</div>`
            : "";

          const hasDecls = dag.order.length > 0;
          const searchHtml = hasDecls ? `
<div class="toc-search-wrap">
  <input type="search" id="toc-search-input" class="toc-search-input" placeholder="${escHtml(langPack.tocSearchPlaceholder)}" aria-label="${escHtml(langPack.tocSearchPlaceholder)}" autocomplete="off" spellcheck="false" />
  <button type="button" id="toc-search-clear" class="toc-search-clear step-hidden" aria-label="${escHtml(langPack.tocSearchClear)}">×</button>
</div>
<div id="toc-search-results" class="toc-search-results step-hidden"></div>` : "";

          drawerBody.innerHTML = `${searchHtml}<nav id="toc-default-nav" aria-label="${escHtml(langPack.drawerTitleToc)}">${chaptersHtml}${secHeading}<ul class="toc-list">${secItemsHtml}</ul></nav>`;

          if (hasDecls) {
            const sInput = document.getElementById("toc-search-input");
            const sClear = document.getElementById("toc-search-clear");
            const sResults = document.getElementById("toc-search-results");
            const defaultNav = document.getElementById("toc-default-nav");
            const searchRows = dag.order.map((entry) => {
              const kindLabel = langPack.kinds[entry.kind] || entry.kind;
              const chLabel = entry.chapterLabel || "";
              const secPart = entry.sec ? langPack.tocSearchSecLabel(entry.sec) : "";
              const hay = (
                entry.id + " " + entry.name + " " + plainSearchText(entry.name) +
                " " + kindLabel + " " + chLabel + " " + plainSearchText(chLabel) + " " + texToPlainText(chLabel) +
                " " + (entry.sec || "") + " " + secPart
              ).toLowerCase();
              return { entry, kindLabel, chLabel, secPart, hay };
            });

            const updateTocSearch = () => {
              const raw = sInput.value;
              tocSearchQuery = raw;
              const q = raw.trim().toLowerCase();
              sClear.classList.toggle("step-hidden", raw.length === 0);
              if (!q) {
                sResults.classList.add("step-hidden");
                sResults.innerHTML = "";
                defaultNav.classList.remove("step-hidden");
                return;
              }
              defaultNav.classList.add("step-hidden");
              sResults.classList.remove("step-hidden");
              const tokens = q.split(/\s+/).filter(Boolean);
              const hits = searchRows.filter((row) => tokens.every((tk) => row.hay.includes(tk)));
              const countHtml = `<div class="toc-search-count">${escHtml(langPack.tocSearchCount(hits.length, searchRows.length))}</div>`;
              if (hits.length === 0) {
                sResults.innerHTML = `${countHtml}<p class="drawer-empty">${escHtml(langPack.tocSearchEmpty)}</p>`;
                return;
              }
              const listHtml = hits.map(({ entry, kindLabel, chLabel, secPart }) => {
                let metaHtml = "";
                if (isMultiChapter && chLabel) {
                  const chRendered = renderer.renderRich(chLabel);
                  metaHtml = secPart
                    ? `<span class="toc-search-meta">${chRendered} · ${escHtml(secPart)}</span>`
                    : `<span class="toc-search-meta">${chRendered}</span>`;
                } else if (secPart) {
                  metaHtml = `<span class="toc-search-meta">${escHtml(secPart)}</span>`;
                }
                return `<li class="toc-search-item"><button type="button" class="toc-search-btn" data-ref="${escHtml(entry.id)}"><span class="toc-search-top"><span class="toc-search-kind">${escHtml(kindLabel)}</span><span class="toc-search-id">${escHtml(entry.id)}</span></span><span class="toc-search-name">${renderer.renderRich(entry.name)}</span>${metaHtml}</button></li>`;
              }).join("");
              sResults.innerHTML = `${countHtml}<ul class="toc-search-list">${listHtml}</ul>`;
            };

            sInput.value = tocSearchQuery;
            if (tocSearchQuery.trim()) updateTocSearch();
            sInput.addEventListener("input", updateTocSearch);
            sInput.addEventListener("keydown", (ev) => {
              if (ev.key === "Escape" && sInput.value.length > 0) {
                ev.preventDefault();
                sInput.value = "";
                updateTocSearch();
              }
            });
            sClear.addEventListener("click", () => {
              sInput.value = "";
              updateTocSearch();
              sInput.focus();
            });
          }
          return;
        }

        if (view.type === "dag") {
          drawerTitle.textContent = langPack.drawerTitleDag;
          const s = langPack.dagStats;
          const sec = langPack.dagSections;
          const listOrNone = (arr, fmt) =>
            arr.length === 0
              ? `<p class="drawer-empty">${escHtml(sec.none)}</p>`
              : `<ul class="dag-list">${arr.map((x) => `<li>${escHtml(fmt(x))}</li>`).join("")}</ul>`;

          const scopeNote = (dag.chapterCount > 1 || dag.provesCount > 0)
            ? `<p class="dag-chapters-note">${escHtml(langPack.dagChaptersNote(dag.chapterCount, dag.provesCount))}</p>`
            : "";

          drawerBody.innerHTML = `
${scopeNote}
<div class="dag-stat-grid">
  <div class="dag-stat"><div class="dag-stat-num">${dag.order.length}</div><div class="dag-stat-label">${escHtml(s.decls)}</div></div>
  <div class="dag-stat"><div class="dag-stat-num">${dag.edgeCount}</div><div class="dag-stat-label">${escHtml(s.edges)}</div></div>
  <div class="dag-stat"><div class="dag-stat-num">${dag.errorCount}</div><div class="dag-stat-label">${escHtml(s.errors)}</div></div>
  <div class="dag-stat"><div class="dag-stat-num">${dag.previewRefs.length}</div><div class="dag-stat-label">${escHtml(s.previews)}</div></div>
</div>
<div class="drawer-section-title">${escHtml(sec.duplicates)}</div>
${listOrNone(dag.duplicateIds, (x) => langPack.dagDupItem(x.id, x.firstChapter, x.secondChapter))}
<div class="drawer-section-title">${escHtml(sec.undefined)}</div>
${listOrNone(dag.undefinedRefs, (x) => langPack.dagUndefItem(x.where, x.id))}
<div class="drawer-section-title">${escHtml(sec.forward)}</div>
${listOrNone(dag.forwardRefs, (x) => langPack.dagForwardItem(x.from, x.to, langPack.sourceKinds[x.sourceKind] || x.sourceKind))}
<div class="drawer-section-title">${escHtml(sec.cycles)}</div>
${listOrNone(dag.cycles, (x) => x)}
<div class="drawer-section-title">${escHtml(sec.previews)}</div>
${listOrNone(dag.previewRefs, (x) => langPack.dagPreviewItem(x.where, x.id))}`;
          return;
        }

        drawerTitle.textContent = langPack.drawerTitleRef;
        const info = dag.registry.get(view.id) || dag.extMap.get(view.id);
        if (!info) {
          drawerBody.innerHTML = `<p class="drawer-empty">${escHtml(langPack.drawerMissing(view.id))}</p>`;
          return;
        }

        const badge = langPack.kinds[info.kind] || info.kind;
        const isOtherChapter = !info.external && info.chapterId !== currentChapterId;
        const metaText = langPack.drawerMeta(
          texToPlainText(info.chapterLabel),
          info.sec,
          info.id,
          isOtherChapter,
          info.external ? (info.chapter || "External") : null
        );

        const bodyHtml = info.external
          ? (info.html || renderer.renderRich(info.body || ""))
          : renderer.renderNodes(info.node.children, null, false);

        const provesArr = Array.from(info.proves || []);
        const provedByArr = Array.from(info.provedBy || []);
        const depsArr = Array.from(info.deps || []);
        const usedByArr = Array.from(info.usedBy || []);

        const renderChips = (ids) =>
          `<div class="chip-list">${ids.map((cid) => {
            const ci = dag.registry.get(cid) || dag.extMap.get(cid);
            const cname = ci ? ci.name : cid;
            const chCue = (ci && !ci.external && ci.chapterId !== info.chapterId)
              ? `<span class="dep-chip-ch">${renderer.renderRich(ci.chapterLabel)}</span>`
              : "";
            return `<button type="button" class="dep-chip" data-ref="${escHtml(cid)}">${renderer.renderRich(cname)}${chCue}</button>`;
          }).join("")}</div>`;

        const provesSectionHtml = provesArr.length > 0
          ? `<div class="drawer-section-title">${escHtml(langPack.drawerProvesHeading)}</div>${renderChips(provesArr)}`
          : "";

        const provedBySectionHtml = provedByArr.length > 0
          ? `<div class="drawer-section-title">${escHtml(langPack.drawerProvedByHeading)}</div>${renderChips(provedByArr)}`
          : "";

        const depsHtml = depsArr.length > 0
          ? renderChips(depsArr)
          : `<p class="drawer-empty">${escHtml(langPack.emptyDeps[info.kind] || langPack.emptyDeps.theorem)}</p>`;

        const usedByHtml = usedByArr.length > 0
          ? renderChips(usedByArr)
          : `<p class="drawer-empty">${escHtml(langPack.drawerNoUsedBy)}</p>`;

        const jumpLabel = isOtherChapter
          ? langPack.drawerJumpChapter(texToPlainText(info.chapterLabel))
          : langPack.drawerJump;
        const jumpBtn = !info.external
          ? `<div style="margin-bottom:0.8rem"><button type="button" class="pbtn" data-jump-id="${escHtml(info.id)}">${escHtml(jumpLabel)}</button></div>`
          : "";

        drawerBody.innerHTML = `
<div class="statement-head" style="margin-bottom:0.15rem">
  <span class="kind-badge">${escHtml(badge)}</span>
  <span class="statement-name">${renderer.renderRich(info.name)}</span>
</div>
<div class="drawer-meta">${escHtml(metaText)}</div>
${jumpBtn}
<div class="drawer-card">${bodyHtml}</div>
${provesSectionHtml}
${provedBySectionHtml}
<div class="drawer-section-title">${escHtml(langPack.drawerDepsHeading)}</div>
${depsHtml}
<div class="drawer-section-title">${escHtml(langPack.drawerUsedByHeading)}</div>
${usedByHtml}`;
      }

      function pushView(view) {
        const top = historyStack[historyStack.length - 1];
        if (!top || top.type !== view.type || top.id !== view.id) {
          historyStack.push(view);
        }
        renderDrawerContent(view);
        openDrawer();
      }

      drawerBack.addEventListener("click", () => {
        if (historyStack.length > 1) {
          historyStack.pop();
          renderDrawerContent(historyStack[historyStack.length - 1]);
        }
      });
      drawerClose.addEventListener("click", closeDrawer);
      backdrop.addEventListener("click", closeDrawer);

      const btnToc = document.getElementById("btn-open-toc");
      if (btnToc) {
        btnToc.addEventListener("click", () => {
          historyStack = [];
          pushView({ type: "toc" });
        });
      }

      document.getElementById("btn-open-dag").addEventListener("click", () => {
        historyStack = [];
        pushView({ type: "dag" });
      });

      attachPracticeControllers(appEl, langPack);

      // Initialize any :::demo containers in the active chapter
      if (global.Pfr3dDemoHost && typeof global.Pfr3dDemoHost.mountAll === "function") {
        global.Pfr3dDemoHost.mountAll(appEl, langPack);
      }

      currentState = {
        lang: currentLang,
        chapterId: currentChapterId,
        showOsub: showOsubOn,
        dag,
        ast: activeChapter.ast,
        openDrawer,
        closeDrawer,
        pushView
      };

      if (prevDrawerOpen && prevHistory.length > 0) {
        historyStack = prevHistory;
        renderDrawerContent(historyStack[historyStack.length - 1]);
        openDrawer();
      } else {
        drawerIsOpen = false;
        historyStack = [];
      }

      if (rOpts.jumpDeclId) {
        requestAnimationFrame(() => scrollAndFlashDecl(rOpts.jumpDeclId));
      } else if (prevAnchor) {
        requestAnimationFrame(() => restoreScrollAnchor(prevAnchor));
      } else if (rOpts.scrollTop) {
        window.scrollTo({ top: 0, behavior: "auto" });
      }
    }

    // Delegated click handler on appEl (bound once across chapter & language switches)
    appEl.addEventListener("click", (e) => {
      if (!currentState) return;

      // Code block copy button
      const copyBtn = e.target.closest("[data-copy-code]");
      if (copyBtn) {
        const block = copyBtn.closest(".code-block");
        const codeEl = block ? block.querySelector("code") : null;
        if (codeEl) {
          const lp = getLangPack(currentLang);
          copyTextFallback(codeEl.textContent || "").then(() => {
            copyBtn.textContent = lp.codeCopied;
            setTimeout(() => { copyBtn.textContent = lp.codeCopy; }, 1400);
          });
        }
        return;
      }

      // Global Hide-Hints individual tap-to-peek
      if (hideHintsOn) {
        const peekEl = e.target.closest(".calc-hint-inner, .calc-endnote");
        if (peekEl) {
          const proofBlock = peekEl.closest(".proof-block");
          if (!proofBlock || !proofBlock.classList.contains("practice-active")) {
            if (!peekEl.classList.contains("is-peeked")) {
              peekEl.classList.add("is-peeked");
              return;
            }
            if (!e.target.closest("[data-ref]")) {
              const sel = window.getSelection ? window.getSelection().toString() : "";
              if (sel.length === 0) {
                peekEl.classList.remove("is-peeked");
                return;
              }
            }
          }
        }
      }

      // Inline chapter link [label](#ch=...)
      const chLink = e.target.closest("[data-ch-link]");
      if (chLink) {
        const nextCh = chLink.dataset.chLink;
        const anchorId = chLink.dataset.chAnchor || null;
        if (nextCh && catalog[nextCh]) {
          renderView(nextCh, currentLang, {
            jumpDeclId: anchorId,
            scrollTop: !anchorId,
            updateHash: true
          });
        }
        return;
      }

      // Chapter switch button inside 2-tier TOC drawer
      const chBtn = e.target.closest("[data-chapter-id]");
      if (chBtn) {
        const nextCh = chBtn.dataset.chapterId;
        if (nextCh && nextCh !== currentChapterId) {
          const keepToc = window.innerWidth >= 1200;
          historyStack = keepToc ? [{ type: "toc" }] : [];
          renderView(nextCh, currentLang, {
            keepDrawer: keepToc,
            updateHash: true,
            scrollTop: true
          });
        } else if (window.innerWidth < 1200) {
          currentState.closeDrawer();
        }
        return;
      }

      // In-chapter TOC section jump
      const tocBtn = e.target.closest("[data-toc-id]");
      if (tocBtn) {
        const target = document.getElementById(tocBtn.dataset.tocId);
        if (target) {
          target.scrollIntoView({ behavior: "smooth", block: "start" });
          appEl.querySelectorAll(".toc-link.active").forEach((el) => el.classList.remove("active"));
          tocBtn.classList.add("active");
          if (window.innerWidth < 1200) currentState.closeDrawer();
        }
        return;
      }

      // Reference link / dependency chip -> open or push Ref card in drawer
      const refBtn = e.target.closest("[data-ref]");
      if (refBtn) {
        currentState.pushView({ type: "ref", id: refBtn.dataset.ref });
        return;
      }

      // Jump to declaration (same chapter OR seamless cross-chapter switch)
      const jumpBtn = e.target.closest("[data-jump-id]");
      if (jumpBtn) {
        const declId = jumpBtn.dataset.jumpId;
        const info = currentState.dag.registry.get(declId);
        if (info && info.chapterId !== currentChapterId) {
          const keepDrawer = window.innerWidth >= 1200;
          renderView(info.chapterId, currentLang, {
            keepDrawer,
            jumpDeclId: declId,
            updateHash: true
          });
        } else {
          syncUrlHash(currentChapterId, currentLang, declId, false);
          scrollAndFlashDecl(declId);
          if (window.innerWidth < 1200) currentState.closeDrawer();
        }
        return;
      }

      // Close drawer when clicking outside drawer/topbar/interactive controls
      if (drawerIsOpen) {
        if (
          e.target.closest("#drawer") ||
          e.target.closest(".topbar") ||
          e.target.closest(".practice-bar") ||
          e.target.closest(".demo-frame") ||
          e.target.closest("button, a, [role='button']")
        ) {
          return;
        }
        const sel = window.getSelection ? window.getSelection().toString() : "";
        if (sel.length > 0) return;
        currentState.closeDrawer();
      }
    });

    appEl.addEventListener("keydown", (e) => {
      if (e.key !== "Enter" && e.key !== " ") return;
      const inlineBtn = e.target.closest(".ref-link, .chapter-link");
      if (inlineBtn && e.target === inlineBtn) {
        e.preventDefault();
        inlineBtn.click();
        return;
      }
      if (!hideHintsOn) return;
      const peekEl = e.target.closest(".calc-hint-inner, .calc-endnote");
      if (!peekEl || e.target !== peekEl) return;
      const proofBlock = peekEl.closest(".proof-block");
      if (proofBlock && proofBlock.classList.contains("practice-active")) return;
      e.preventDefault();
      peekEl.classList.toggle("is-peeked");
    });

    document.addEventListener("keydown", (e) => {
      if (e.defaultPrevented) return;
      if (e.key === "Escape" && drawerIsOpen && currentState) {
        currentState.closeDrawer();
      }
    });

    window.addEventListener("hashchange", () => {
      if (suppressHashChange) return;
      const rawHash = (window.location.hash || "").replace(/^#/, "");
      const st = parseUrlState();
      const nextLang = (st.lang && availableLangs.includes(normalizeLang(st.lang)))
        ? normalizeLang(st.lang)
        : currentLang;
      const nextCh = (st.ch && catalog[st.ch])
        ? st.ch
        : (!rawHash ? pickDefaultChapter(nextLang) : currentChapterId);

      if (nextLang !== currentLang || nextCh !== currentChapterId) {
        renderView(nextCh, nextLang, {
          jumpDeclId: st.id || null,
          scrollTop: !st.id,
          updateHash: false
        });
      } else if (st.id) {
        scrollAndFlashDecl(st.id);
      }
    });

    window.addEventListener("beforeunload", () => {
      if (global.Pfr3dDemoHost && typeof global.Pfr3dDemoHost.unmountAll === "function") {
        global.Pfr3dDemoHost.unmountAll();
      }
    });

    renderView(currentChapterId, currentLang, {
      jumpDeclId: urlInit.id || null,
      updateHash: false
    });

    return {
      getState: () => currentState,
      setLang: (code) => {
        const c = normalizeLang(code);
        if (availableLangs.includes(c) && c !== currentLang) {
          renderView(currentChapterId, c, { preserveContext: true, updateHash: true, replaceHash: true });
        }
      },
      setChapter: (chId, anchorDeclId) => {
        if (catalog[chId]) {
          renderView(chId, currentLang, {
            jumpDeclId: anchorDeclId || null,
            scrollTop: !anchorDeclId,
            updateHash: true
          });
        }
      },
      setShowOsub: (flag) => {
        const next = Boolean(flag);
        if (next !== showOsubOn) {
          showOsubOn = next;
          try { localStorage.setItem(OSUB_KEY, showOsubOn ? "1" : "0"); } catch (_) {}
          renderView(currentChapterId, currentLang, {
            preserveContext: true,
            updateHash: false
          });
        }
      }
    };
  }

  global.BookEngine = {
    mount,
    registerChapter,
    registerRegistry,
    I18N,
    texToMathML: (tex, displayMode, mathOpts) => renderMath(tex, Boolean(displayMode), mathOpts),
    renderDisplayMath,
    parseBlocks,
    analyzeDAG
  };
})(window);
