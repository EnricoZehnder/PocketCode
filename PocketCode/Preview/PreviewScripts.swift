import Foundation

/// JavaScript injected into every previewed page. It forwards console output and errors to the
/// native console through `window.webkit.messageHandlers.pocketcode`, and implements the element
/// inspector and CSS hot reload. It never sends data anywhere else.
enum PreviewScripts {
    static func bootstrap(errorOverlay: Bool, captureConsole: Bool) -> String {
        """
        (function () {
          if (window.__pocketcode) return;
          var post = function (payload) {
            try { window.webkit.messageHandlers.pocketcode.postMessage(payload); } catch (e) {}
          };
          var captureConsole = \(captureConsole ? "true" : "false");
          var showOverlay = \(errorOverlay ? "true" : "false");

          function describe(value, depth) {
            depth = depth || 0;
            if (value === undefined) return "undefined";
            if (value === null) return "null";
            if (typeof value === "string") return depth === 0 ? value : JSON.stringify(value);
            if (typeof value === "function") return "ƒ " + (value.name || "anonymous") + "()";
            if (typeof value === "symbol" || typeof value === "bigint") return String(value);
            if (value instanceof Error) return value.name + ": " + value.message;
            if (typeof Element !== "undefined" && value instanceof Element) {
              var s = "<" + value.tagName.toLowerCase();
              if (value.id) s += ' id="' + value.id + '"';
              if (value.className && typeof value.className === "string") s += ' class="' + value.className + '"';
              return s + ">";
            }
            if (typeof value !== "object") return String(value);
            if (depth > 3) return Array.isArray(value) ? "[…]" : "{…}";
            try {
              var seen = [];
              return JSON.stringify(value, function (k, v) {
                if (typeof v === "object" && v !== null) {
                  if (seen.indexOf(v) !== -1) return "[Circular]";
                  seen.push(v);
                }
                if (typeof v === "function") return "ƒ " + (v.name || "anonymous") + "()";
                if (v === undefined) return "undefined";
                return v;
              }, 2);
            } catch (e) { return String(value); }
          }

          function format(args) {
            var parts = [];
            for (var i = 0; i < args.length; i++) parts.push(describe(args[i], 0));
            return parts.join(" ");
          }

          function callerLocation() {
            try {
              var lines = (new Error().stack || "").split("\\n");
              for (var i = 0; i < lines.length; i++) {
                var l = lines[i];
                if (l.indexOf("pocketcode://") !== -1 && l.indexOf("__pocketcode_bootstrap") === -1) {
                  var m = l.match(/pocketcode:\\/\\/[^/]+\\/(.*)$/);
                  if (m) return m[1];
                }
              }
            } catch (e) {}
            return null;
          }

          if (captureConsole) {
            ["log", "info", "warn", "error", "debug"].forEach(function (level) {
              var original = console[level];
              console[level] = function () {
                post({ type: "console", level: level, message: format(arguments), source: callerLocation() });
                if (original) original.apply(console, arguments);
              };
            });
            var originalTable = console.table;
            console.table = function (data) {
              post({ type: "console", level: "log", message: describe(data, 1), source: callerLocation() });
              if (originalTable) originalTable.apply(console, arguments);
            };
            var originalAssert = console.assert;
            console.assert = function (cond) {
              if (!cond) post({ type: "console", level: "error", message: "Assertion failed: " + format(Array.prototype.slice.call(arguments, 1)), source: callerLocation() });
              if (originalAssert) originalAssert.apply(console, arguments);
            };
            var originalClear = console.clear;
            console.clear = function () { post({ type: "clear" }); if (originalClear) originalClear.apply(console); };
          }

          function overlay(message, source) {
            if (!showOverlay || !document.body) return;
            var box = document.getElementById("__pocketcode_error_overlay");
            if (!box) {
              box = document.createElement("div");
              box.id = "__pocketcode_error_overlay";
              box.setAttribute("style", "position:fixed;left:8px;right:8px;bottom:8px;z-index:2147483647;max-height:40vh;overflow:auto;" +
                "background:rgba(40,10,14,.96);color:#ffd7d9;border:1px solid #ff5c66;border-radius:12px;padding:12px 36px 12px 12px;" +
                "font:12px/1.45 ui-monospace,Menlo,monospace;white-space:pre-wrap;box-shadow:0 8px 30px rgba(0,0,0,.4)");
              var close = document.createElement("button");
              close.textContent = "✕";
              close.setAttribute("style", "position:absolute;top:6px;right:8px;background:none;border:0;color:#ffd7d9;font-size:16px");
              close.onclick = function () { box.remove(); };
              box.appendChild(close);
              box.appendChild(document.createElement("div"));
              document.body.appendChild(box);
            }
            var list = box.lastChild;
            var item = document.createElement("div");
            item.textContent = "⛔︎ " + message + (source ? "\\n   at " + source : "");
            list.appendChild(item);
          }

          window.addEventListener("error", function (event) {
            if (event.target && event.target !== window && (event.target.src || event.target.href)) {
              var url = event.target.src || event.target.href;
              post({ type: "console", level: "error", message: "Failed to load resource: " + url, source: null });
              return;
            }
            var src = event.filename ? event.filename.replace(/^pocketcode:\\/\\/[^/]+\\//, "") + ":" + event.lineno + ":" + event.colno : null;
            var stack = event.error && event.error.stack ? String(event.error.stack) : null;
            post({ type: "console", level: "error", message: event.message || "Script error", source: src, details: stack });
            overlay(event.message || "Script error", src);
          }, true);

          window.addEventListener("unhandledrejection", function (event) {
            var reason = event.reason;
            var message = "Unhandled promise rejection: " + describe(reason, 0);
            post({ type: "console", level: "error", message: message, source: null, details: reason && reason.stack ? String(reason.stack) : null });
            overlay(message, null);
          });

          // MARK: Inspector
          var inspecting = false, highlight = null;
          function ensureHighlight() {
            if (highlight) return highlight;
            highlight = document.createElement("div");
            highlight.id = "__pocketcode_highlight";
            highlight.setAttribute("style", "position:fixed;pointer-events:none;z-index:2147483646;background:rgba(79,124,255,.18);outline:2px solid #4f7cff;border-radius:2px;transition:all .08s");
            document.documentElement.appendChild(highlight);
            return highlight;
          }
          function cssPath(el) {
            var parts = [];
            while (el && el.nodeType === 1 && parts.length < 6) {
              var p = el.tagName.toLowerCase();
              if (el.id) { p += "#" + el.id; parts.unshift(p); break; }
              if (el.classList.length) p += "." + Array.prototype.slice.call(el.classList, 0, 2).join(".");
              parts.unshift(p);
              el = el.parentElement;
            }
            return parts.join(" › ");
          }
          var styleProps = ["display", "position", "box-sizing", "width", "height", "margin", "padding", "border", "border-radius",
            "color", "background-color", "background-image", "font-family", "font-size", "font-weight", "line-height", "text-align",
            "flex-direction", "justify-content", "align-items", "gap", "grid-template-columns", "opacity", "z-index", "overflow", "transform", "box-shadow"];
          function onTap(event) {
            if (!inspecting) return;
            event.preventDefault();
            event.stopPropagation();
            var el = event.target;
            if (!el || el.id === "__pocketcode_highlight") return;
            var r = el.getBoundingClientRect();
            var h = ensureHighlight();
            h.style.left = r.left + "px"; h.style.top = r.top + "px"; h.style.width = r.width + "px"; h.style.height = r.height + "px";
            var cs = getComputedStyle(el);
            var styles = {};
            styleProps.forEach(function (p) { styles[p] = cs.getPropertyValue(p); });
            var html = el.outerHTML || "";
            if (html.length > 6000) html = html.slice(0, 6000) + "\\n…";
            post({ type: "inspect", tag: el.tagName.toLowerCase(), path: cssPath(el), id: el.id || "",
                   classes: Array.prototype.slice.call(el.classList), html: html, styles: styles,
                   box: { x: Math.round(r.left), y: Math.round(r.top), width: Math.round(r.width), height: Math.round(r.height) } });
          }
          document.addEventListener("click", onTap, true);

          window.__pocketcode = {
            setInspecting: function (on) {
              inspecting = !!on;
              if (!on && highlight) { highlight.remove(); highlight = null; }
            },
            reloadCSS: function () {
              var stamp = Date.now();
              var links = document.querySelectorAll('link[rel~="stylesheet"]');
              links.forEach(function (link) {
                var url = new URL(link.href, location.href);
                url.searchParams.set("pcv", stamp);
                link.href = url.toString();
              });
              return links.length;
            },
            scrollPosition: function () { return [window.scrollX, window.scrollY]; },
            viewport: function () { return [window.innerWidth, window.innerHeight]; }
          };
          post({ type: "ready", url: location.href });
        })();
        //# sourceURL=__pocketcode_bootstrap.js
        """
    }
}
