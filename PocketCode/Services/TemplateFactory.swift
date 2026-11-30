import Foundation

/// Generates the real, editable source files for each project template.
enum TemplateFactory {
    struct Output {
        var files: [String: String]
        var folders: [String]
        var entryFile: String?
        var openFirst: String?
    }

    static func make(_ template: ProjectTemplate, projectName: String) -> Output {
        let title = projectName.replacingOccurrences(of: "<", with: "").replacingOccurrences(of: ">", with: "")
        switch template {
        case .blank, .custom, .imported, .github:
            return Output(files: ["README.md": "# \(title)\n\nCreated with PocketCode.\n"], folders: [], entryFile: nil, openFirst: "README.md")
        case .website:
            return Output(files: [
                "index.html": websiteHTML(title),
                "style.css": websiteCSS,
                "script.js": websiteJS,
                "assets/logo.svg": logoSVG,
            ], folders: ["assets"], entryFile: "index.html", openFirst: "index.html")
        case .portfolio:
            return Output(files: [
                "index.html": portfolioHTML(title),
                "css/style.css": portfolioCSS,
                "js/main.js": portfolioJS,
                "assets/avatar.svg": avatarSVG,
            ], folders: ["assets", "css", "js"], entryFile: "index.html", openFirst: "index.html")
        case .landingPage:
            return Output(files: [
                "index.html": landingHTML(title),
                "styles.css": landingCSS,
                "app.js": landingJS,
                "assets/logo.svg": logoSVG,
            ], folders: ["assets"], entryFile: "index.html", openFirst: "index.html")
        case .jsPlayground:
            return Output(files: [
                "playground.js": playgroundJS,
                "index.html": playgroundHTML(title),
                "README.md": "# \(title)\n\nTap **Run** (▶︎) in the editor to execute `playground.js` with JavaScriptCore on your iPhone. `console.log` output appears in the console.\n\nTap the eye button to load `index.html`, which runs the same script inside WebKit.\n",
            ], folders: [], entryFile: "index.html", openFirst: "playground.js")
        case .typeScript:
            return Output(files: [
                "index.html": tsHTML(title),
                "src/main.ts": tsMain,
                "src/greeter.ts": tsGreeter,
                "style.css": tsCSS,
                "tsconfig.json": tsConfig,
            ], folders: ["src"], entryFile: "index.html", openFirst: "src/main.ts")
        case .markdownNotes:
            return Output(files: [
                "README.md": markdownReadme(title),
                "notes/ideas.md": "# Ideas\n\n- [ ] Build something small every day\n- [ ] Write about it\n\n> Tip: tap the eye button to see this note rendered.\n",
                "notes/snippets.md": "# Snippets\n\n```js\nconst sum = (...n) => n.reduce((a, b) => a + b, 0);\n```\n\n| Shortcut | Action |\n|---|---|\n| ⌘S | Save |\n| ⌘P | Command palette |\n",
            ], folders: ["notes"], entryFile: "README.md", openFirst: "README.md")
        case .json:
            return Output(files: [
                "data.json": jsonData,
                "schema.json": jsonSchema,
                "README.md": "# \(title)\n\nOpen `data.json` and tap the eye button to browse it in the JSON viewer. Syntax errors are reported in the editor status bar.\n",
            ], folders: [], entryFile: "data.json", openFirst: "data.json")
        case .python:
            return Output(files: [
                "main.py": pythonMain,
                "utils/helpers.py": pythonHelpers,
                "utils/__init__.py": "",
                "requirements.txt": "# Add your dependencies here\n",
                "README.md": "# \(title)\n\nPython files get full syntax highlighting, formatting-free editing, auto-indent and search in PocketCode.\n\n**Note:** iOS does not allow apps to ship a general purpose Python interpreter for running your scripts, so these files are for editing only. Sync them with GitHub or export them to run elsewhere.\n",
            ], folders: ["utils"], entryFile: nil, openFirst: "main.py")
        }
    }

    // MARK: - Website

    static func websiteHTML(_ title: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>\(title)</title>
          <link rel="stylesheet" href="style.css">
        </head>
        <body>
          <main class="card">
            <img src="assets/logo.svg" alt="Logo" class="logo" width="72" height="72">
            <h1>\(title)</h1>
            <p>Edit <code>index.html</code>, <code>style.css</code> and <code>script.js</code>, then tap the eye to preview.</p>
            <button id="counter" type="button">Clicked 0 times</button>
          </main>
          <script src="script.js"></script>
        </body>
        </html>

        """
    }

    static let websiteCSS = """
    :root {
      --bg: #0b1020;
      --card: #151b2e;
      --text: #e6e9f2;
      --accent: #4f7cff;
    }

    * { box-sizing: border-box; }

    body {
      margin: 0;
      min-height: 100vh;
      display: grid;
      place-items: center;
      background: var(--bg);
      color: var(--text);
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    }

    .card {
      width: min(90vw, 420px);
      padding: 32px;
      border-radius: 20px;
      background: var(--card);
      text-align: center;
      box-shadow: 0 20px 50px rgba(0, 0, 0, 0.35);
    }

    .logo { margin-bottom: 8px; }

    code {
      padding: 2px 6px;
      border-radius: 6px;
      background: rgba(255, 255, 255, 0.08);
    }

    button {
      margin-top: 16px;
      padding: 12px 22px;
      border: 0;
      border-radius: 12px;
      background: var(--accent);
      color: white;
      font-size: 16px;
      font-weight: 600;
      cursor: pointer;
      transition: transform 0.15s ease;
    }

    button:active { transform: scale(0.96); }

    """

    static let websiteJS = """
    const button = document.getElementById("counter");
    let count = 0;

    button.addEventListener("click", () => {
      count += 1;
      button.textContent = `Clicked ${count} time${count === 1 ? "" : "s"}`;
      console.log("Button clicked", count);
    });

    console.info("script.js loaded");

    """

    static let logoSVG = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <rect width="64" height="64" rx="14" fill="#11162a"/>
      <path d="M24 20 L14 32 L24 44" fill="none" stroke="#7aa2ff" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>
      <path d="M40 20 L50 32 L40 44" fill="none" stroke="#a78bfa" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="32" cy="32" r="4" fill="#e6e9f2"/>
    </svg>

    """

    // MARK: - Portfolio

    static func portfolioHTML(_ title: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>\(title)</title>
          <link rel="stylesheet" href="css/style.css">
        </head>
        <body>
          <header class="site-header">
            <a class="brand" href="#top">\(title)</a>
            <nav>
              <a href="#work">Work</a>
              <a href="#about">About</a>
              <a href="#contact">Contact</a>
            </nav>
          </header>

          <section id="top" class="hero">
            <img src="assets/avatar.svg" alt="Avatar" class="avatar">
            <h1>Hi, I'm Alex.</h1>
            <p class="lead">I design and build thoughtful digital products.</p>
          </section>

          <section id="work">
            <h2>Selected Work</h2>
            <div class="filters">
              <button class="chip active" data-filter="all">All</button>
              <button class="chip" data-filter="web">Web</button>
              <button class="chip" data-filter="mobile">Mobile</button>
            </div>
            <div class="grid">
              <article class="project" data-kind="web"><h3>Atlas</h3><p>Travel planning web app.</p></article>
              <article class="project" data-kind="mobile"><h3>Pulse</h3><p>Habit tracker for iOS.</p></article>
              <article class="project" data-kind="web"><h3>Ledger</h3><p>Finance dashboard.</p></article>
              <article class="project" data-kind="mobile"><h3>Tide</h3><p>Surf forecast companion.</p></article>
            </div>
          </section>

          <section id="about">
            <h2>About</h2>
            <p>Product designer and front-end developer focused on clarity, speed and accessibility.</p>
          </section>

          <section id="contact">
            <h2>Contact</h2>
            <form id="contact-form">
              <input name="name" placeholder="Your name" required>
              <input name="email" type="email" placeholder="Email" required>
              <textarea name="message" rows="4" placeholder="Message" required></textarea>
              <button type="submit">Send</button>
              <p id="form-status" role="status"></p>
            </form>
          </section>

          <footer>© <span id="year"></span> \(title)</footer>
          <script src="js/main.js"></script>
        </body>
        </html>

        """
    }

    static let portfolioCSS = """
    :root { --bg: #0d0f14; --surface: #161a22; --text: #eef1f6; --muted: #98a2b3; --accent: #8b7cff; }
    * { box-sizing: border-box; }
    html { scroll-behavior: smooth; }
    body { margin: 0; background: var(--bg); color: var(--text); font: 16px/1.6 -apple-system, system-ui, sans-serif; }
    section, footer { padding: 56px 24px; max-width: 960px; margin: 0 auto; }
    .site-header { position: sticky; top: 0; display: flex; justify-content: space-between; align-items: center; padding: 14px 24px; background: rgba(13, 15, 20, 0.8); backdrop-filter: blur(12px); z-index: 10; }
    .brand { color: var(--text); font-weight: 700; text-decoration: none; }
    nav a { color: var(--muted); margin-left: 16px; text-decoration: none; }
    nav a:hover { color: var(--text); }
    .hero { text-align: center; padding-top: 80px; }
    .avatar { width: 112px; height: 112px; border-radius: 50%; }
    .lead { color: var(--muted); font-size: 1.15rem; }
    .filters { display: flex; gap: 8px; margin-bottom: 16px; }
    .chip { border: 1px solid #2a3040; background: transparent; color: var(--muted); border-radius: 999px; padding: 6px 14px; }
    .chip.active { background: var(--accent); border-color: var(--accent); color: white; }
    .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(200px, 1fr)); gap: 16px; }
    .project { background: var(--surface); border-radius: 16px; padding: 20px; transition: transform .2s, opacity .2s; }
    .project:hover { transform: translateY(-3px); }
    .project.hidden { display: none; }
    form { display: grid; gap: 12px; }
    input, textarea { background: var(--surface); border: 1px solid #2a3040; color: var(--text); border-radius: 10px; padding: 12px; font: inherit; }
    button[type=submit] { background: var(--accent); color: white; border: 0; border-radius: 10px; padding: 12px; font-weight: 600; }
    footer { color: var(--muted); text-align: center; }

    """

    static let portfolioJS = """
    document.getElementById("year").textContent = new Date().getFullYear();

    const chips = document.querySelectorAll(".chip");
    const projects = document.querySelectorAll(".project");

    chips.forEach((chip) => {
      chip.addEventListener("click", () => {
        chips.forEach((c) => c.classList.remove("active"));
        chip.classList.add("active");
        const filter = chip.dataset.filter;
        projects.forEach((p) => {
          p.classList.toggle("hidden", filter !== "all" && p.dataset.kind !== filter);
        });
      });
    });

    document.getElementById("contact-form").addEventListener("submit", (event) => {
      event.preventDefault();
      const data = Object.fromEntries(new FormData(event.target));
      console.log("Form submitted", data);
      document.getElementById("form-status").textContent = `Thanks, ${data.name}! (Demo: nothing was sent.)`;
      event.target.reset();
    });

    """

    static let avatarSVG = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120">
      <defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#8b7cff"/><stop offset="1" stop-color="#4fb0ff"/></linearGradient></defs>
      <circle cx="60" cy="60" r="60" fill="url(#g)"/>
      <circle cx="60" cy="48" r="20" fill="#0d0f14" opacity="0.85"/>
      <path d="M24 102c6-20 22-30 36-30s30 10 36 30" fill="#0d0f14" opacity="0.85"/>
    </svg>

    """

    // MARK: - Landing page

    static func landingHTML(_ title: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>\(title)</title>
          <link rel="stylesheet" href="styles.css">
        </head>
        <body>
          <header class="nav">
            <img src="assets/logo.svg" alt="" width="32" height="32">
            <strong>\(title)</strong>
            <a href="#pricing" class="nav-cta">Get started</a>
          </header>

          <section class="hero">
            <h1>Ship faster with less effort.</h1>
            <p>A focused toolkit that turns ideas into products in days, not months.</p>
            <a href="#pricing" class="button">Start free trial</a>
          </section>

          <section class="features">
            <div class="feature reveal"><h3>⚡ Fast</h3><p>Optimised from the first byte.</p></div>
            <div class="feature reveal"><h3>🔒 Secure</h3><p>Private by default.</p></div>
            <div class="feature reveal"><h3>🧩 Flexible</h3><p>Adapts to how you work.</p></div>
          </section>

          <section id="pricing" class="pricing">
            <h2>Pricing</h2>
            <label class="toggle"><input type="checkbox" id="yearly"> Bill yearly (save 20%)</label>
            <div class="plans">
              <div class="plan"><h3>Starter</h3><p class="price" data-monthly="9">$9</p><p>per month</p></div>
              <div class="plan featured"><h3>Pro</h3><p class="price" data-monthly="29">$29</p><p>per month</p></div>
            </div>
          </section>

          <section class="faq">
            <h2>FAQ</h2>
            <details><summary>Can I cancel anytime?</summary><p>Yes, with one tap.</p></details>
            <details><summary>Is there a free plan?</summary><p>The trial is free for 14 days.</p></details>
          </section>

          <footer>Made with PocketCode</footer>
          <script src="app.js"></script>
        </body>
        </html>

        """
    }

    static let landingCSS = """
    :root { --bg: #08090c; --surface: #12141a; --text: #f2f4f8; --muted: #9aa3b2; --accent: #5b8cff; --accent-2: #a46bff; }
    * { box-sizing: border-box; }
    body { margin: 0; background: var(--bg); color: var(--text); font: 16px/1.6 -apple-system, system-ui, sans-serif; }
    .nav { display: flex; align-items: center; gap: 10px; padding: 16px 24px; }
    .nav-cta { margin-left: auto; color: var(--text); text-decoration: none; border: 1px solid #2b2f3a; padding: 6px 14px; border-radius: 999px; }
    .hero { text-align: center; padding: 80px 24px; background: radial-gradient(60% 60% at 50% 0%, rgba(91, 140, 255, .25), transparent); }
    .hero h1 { font-size: clamp(2rem, 7vw, 3.5rem); line-height: 1.1; margin: 0 0 16px; }
    .hero p { color: var(--muted); max-width: 520px; margin: 0 auto 28px; }
    .button { display: inline-block; padding: 14px 26px; border-radius: 12px; background: linear-gradient(135deg, var(--accent), var(--accent-2)); color: white; text-decoration: none; font-weight: 600; }
    .features { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 16px; padding: 24px; max-width: 960px; margin: 0 auto; }
    .feature { background: var(--surface); padding: 22px; border-radius: 16px; }
    .reveal { opacity: 0; transform: translateY(16px); transition: all .6s ease; }
    .reveal.visible { opacity: 1; transform: none; }
    .pricing, .faq { max-width: 720px; margin: 0 auto; padding: 48px 24px; text-align: center; }
    .plans { display: grid; grid-template-columns: 1fr 1fr; gap: 16px; margin-top: 20px; }
    .plan { background: var(--surface); border-radius: 16px; padding: 20px; }
    .plan.featured { outline: 2px solid var(--accent); }
    .price { font-size: 2.2rem; font-weight: 700; margin: 8px 0 0; }
    .faq { text-align: left; }
    details { background: var(--surface); border-radius: 12px; padding: 14px 16px; margin-bottom: 10px; }
    summary { cursor: pointer; font-weight: 600; }
    footer { text-align: center; color: var(--muted); padding: 32px; }

    """

    static let landingJS = """
    // Reveal feature cards as they scroll into view.
    const observer = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) entry.target.classList.add("visible");
      });
    }, { threshold: 0.2 });
    document.querySelectorAll(".reveal").forEach((el) => observer.observe(el));

    // Monthly / yearly pricing toggle.
    const yearly = document.getElementById("yearly");
    yearly.addEventListener("change", () => {
      document.querySelectorAll(".price").forEach((price) => {
        const monthly = Number(price.dataset.monthly);
        const value = yearly.checked ? Math.round(monthly * 12 * 0.8) : monthly;
        price.textContent = `$${value}`;
        price.nextElementSibling.textContent = yearly.checked ? "per year" : "per month";
      });
      console.log("Billing period:", yearly.checked ? "yearly" : "monthly");
    });

    """

    // MARK: - JavaScript playground

    static let playgroundJS = """
    // JavaScript Playground
    // Tap ▶︎ Run to execute this file on your iPhone with JavaScriptCore.

    function fibonacci(n) {
      const seq = [0, 1];
      while (seq.length < n) seq.push(seq.at(-1) + seq.at(-2));
      return seq.slice(0, n);
    }

    console.log("Fibonacci:", fibonacci(10).join(", "));

    const people = [
      { name: "Ada", born: 1815 },
      { name: "Grace", born: 1906 },
      { name: "Linus", born: 1969 },
    ];

    const sorted = [...people].sort((a, b) => b.born - a.born);
    console.table ? console.table(sorted) : console.log(sorted);
    console.warn("This is a warning");

    const total = people.reduce((sum, p) => sum + p.born, 0);
    console.info(`Average birth year: ${Math.round(total / people.length)}`);

    """

    static func playgroundHTML(_ title: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>\(title)</title>
          <style>
            body { font: 15px/1.5 ui-monospace, Menlo, monospace; background: #0f1117; color: #d7dae0; padding: 16px; }
            h1 { font-family: -apple-system, system-ui; font-size: 20px; }
          </style>
        </head>
        <body>
          <h1>\(title)</h1>
          <p>Open the console (terminal icon) to see the output of <code>playground.js</code>.</p>
          <script src="playground.js"></script>
        </body>
        </html>

        """
    }

    // MARK: - TypeScript

    static func tsHTML(_ title: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0">
          <title>\(title)</title>
          <link rel="stylesheet" href="style.css">
        </head>
        <body>
          <div id="app"></div>
          <!-- PocketCode strips TypeScript types on the fly, so .ts modules load directly. -->
          <script type="module" src="src/main.ts"></script>
        </body>
        </html>

        """
    }

    static let tsMain = """
    import { Greeter, type Mood } from "./greeter.ts";

    const app = document.getElementById("app") as HTMLDivElement;
    const greeter = new Greeter("PocketCode");

    function render(mood: Mood): void {
      app.innerHTML = `
        <h1>${greeter.greet(mood)}</h1>
        <div class="row">
          <button data-mood="happy">Happy</button>
          <button data-mood="focused">Focused</button>
          <button data-mood="sleepy">Sleepy</button>
        </div>`;
      app.querySelectorAll<HTMLButtonElement>("button").forEach((b) => {
        b.addEventListener("click", () => render(b.dataset.mood as Mood));
      });
      console.log(`Rendered mood: ${mood}`);
    }

    render("happy");

    """

    static let tsGreeter = """
    export type Mood = "happy" | "focused" | "sleepy";

    const emoji: Record<Mood, string> = {
      happy: "😄",
      focused: "🎯",
      sleepy: "😴",
    };

    export class Greeter {
      constructor(private readonly name: string) {}

      greet(mood: Mood): string {
        return `${emoji[mood]} Hello from ${this.name}!`;
      }
    }

    """

    static let tsCSS = """
    body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: #0c111d; color: #e7ecf5; font-family: -apple-system, system-ui, sans-serif; }
    .row { display: flex; gap: 10px; justify-content: center; }
    button { padding: 10px 16px; border-radius: 10px; border: 1px solid #31405e; background: #18223a; color: inherit; font-size: 15px; }

    """

    static let tsConfig = """
    {
      "compilerOptions": {
        "target": "ES2022",
        "module": "ESNext",
        "strict": true,
        "lib": ["DOM", "ES2022"]
      },
      "include": ["src"]
    }

    """

    // MARK: - Markdown / JSON / Python

    static func markdownReadme(_ title: String) -> String {
        """
        # \(title)

        Welcome to your notes. Tap the **eye** button to see them rendered.

        ## Formatting

        - **Bold**, *italic* and `inline code`
        - [Links](https://developer.apple.com)
        - Lists and checkboxes

        1. Write
        2. Preview
        3. Repeat

        ```swift
        print("Hello, PocketCode!")
        ```

        > Notes are stored locally on your iPhone.

        """
    }

    static let jsonData = """
    {
      "name": "PocketCode",
      "version": "1.0.0",
      "features": ["editor", "preview", "console", "formatter"],
      "settings": {
        "theme": "dark",
        "fontSize": 13,
        "autoSave": true
      },
      "contributors": [
        { "name": "Ada", "role": "Engineer" },
        { "name": "Grace", "role": "Designer" }
      ]
    }

    """

    static let jsonSchema = """
    {
      "$schema": "https://json-schema.org/draft/2020-12/schema",
      "type": "object",
      "required": ["name", "version"],
      "properties": {
        "name": { "type": "string" },
        "version": { "type": "string" },
        "features": { "type": "array", "items": { "type": "string" } }
      }
    }

    """

    static let pythonMain = """
    \"\"\"Entry point for the scripts in this project.\"\"\"
    from utils.helpers import word_count, slugify


    def main() -> None:
        text = "PocketCode makes coding on iPhone a pleasure"
        print(f"Words: {word_count(text)}")
        print(f"Slug: {slugify(text)}")

        squares = {n: n * n for n in range(1, 6)}
        for number, square in squares.items():
            print(f"{number}² = {square}")


    if __name__ == "__main__":
        main()

    """

    static let pythonHelpers = """
    import re


    def word_count(text: str) -> int:
        \"\"\"Return the number of words in text.\"\"\"
        return len(text.split())


    def slugify(text: str) -> str:
        \"\"\"Convert text to a URL friendly slug.\"\"\"
        text = text.lower().strip()
        text = re.sub(r"[^a-z0-9]+", "-", text)
        return text.strip("-")

    """
}
