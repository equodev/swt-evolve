package dev.equo.swt;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Defines a Browser's registered {@code BrowserFunction}s in a served document before the page's
 * own scripts run, as the native backends do. The embedding page can only script the iframe once
 * its document has loaded, which is too late for a page that calls a function from a top-level
 * script or from {@code onload}.
 *
 * <p>The script is the first child of {@code <head>}. It reads the Browser's id from the iframe's
 * {@code name} ({@code equo-browser-<id>}), asks {@code /equo-browser-function} for the names
 * registered on it with a synchronous GET, and defines the same synchronous-XHR shims as
 * {@code _injectBrowserFunction} in {@code browser_evolve.dart}, which re-defines them after load
 * for functions registered later. The endpoint is resolved against the embedding page's base URI,
 * because the served document's own {@code <base href>} may point at the proxied site.
 *
 * <p>It also reports the document's title to the Browser as soon as the parser reaches it, and
 * each later change, as the native backends do: an {@value #TITLE_EVENT} event on the iframe,
 * whose {@code detail} is the title. The page's {@code load} can come seconds later. Until the
 * body starts it watches the whole document, then only the {@code <head>}. The desktop's copy of
 * this watcher, which posts to a JavaScript channel, is {@code _titleWatchSource} in
 * {@code browser_evolve.dart}: a change to one goes to both.
 *
 * <p>It first puts the stylesheet the Browser sets on its iframe for the application's scroll bars
 * ahead of the document's own styles, so the page shows those bars from its first paint and a page
 * that styles its scroll bars still has the last word.
 */
final class BrowserFunctionBootstrap {

    private BrowserFunctionBootstrap() {
    }

    /**
     * The iframe attribute holding the stylesheet that gives the document the application's scroll
     * bars, and the id of the {@code <style>} it goes in; {@code browser_scrollbar_style.dart} sets
     * the one and restyles the other when the theme changes.
     */
    static final String SCROLLBAR_STYLE_ATTRIBUTE = "data-evolve-scrollbar-style";
    static final String SCROLLBAR_STYLE_ID = "evolve-scrollbar-style";

    /** The event the iframe receives with each new title of its document. */
    static final String TITLE_EVENT = "equo-browser-title";

    static final String SCRIPT = "<script>(function(){try{"
            + "var f=window.frameElement,m=f&&/^equo-browser-(-?\\d+)$/.exec(f.name);if(!m)return;"
            + "var sc=f.getAttribute('" + SCROLLBAR_STYLE_ATTRIBUTE + "'),sr=document.head||document.documentElement;"
            + "if(sc&&sr){var ss=document.createElement('style');ss.id='" + SCROLLBAR_STYLE_ID + "';"
            + "ss.textContent=sc;sr.insertBefore(ss,sr.firstChild);}"
            + "var w={subtree:true,childList:true,characterData:true},o=new MutationObserver(t),"
            + "last='',inHead=false;"
            + "function t(){var s=document.title;if(s&&s!==last){last=s;"
            + "try{f.dispatchEvent(new CustomEvent('" + TITLE_EVENT + "',{detail:s}));}catch(e){}}"
            + "if(!inHead&&document.body&&document.head){inHead=true;o.disconnect();o.observe(document.head,w);}}"
            + "o.observe(document,w);t();"
            + "var id=+m[1],ep=new URL('equo-browser-function',f.ownerDocument.baseURI).href;"
            + "var x=new XMLHttpRequest();x.open('GET',ep+'?browserId='+id,false);x.send();"
            + "if(x.status!==200)return;"
            + "JSON.parse(x.responseText).names.forEach(function(n){window[n]=function(){"
            + "var r=new XMLHttpRequest();r.open('POST',ep,false);"
            + "r.setRequestHeader('Content-Type','application/json');"
            + "r.send(JSON.stringify({browserId:id,name:n,args:Array.prototype.slice.call(arguments)}));"
            + "if(r.status!==200)throw new Error('browser function failed: '+r.status);"
            + "var v=JSON.parse(r.responseText);if(v&&v.error!=null)throw new Error(v.error);"
            + "return v?v.value:undefined;};});"
            + "}catch(e){}})();</script>";

    private static final Pattern HEAD_TAG = Pattern.compile("<head(\\s[^>]*)?>", Pattern.CASE_INSENSITIVE);
    private static final Pattern DOCTYPE = Pattern.compile("<!doctype[^>]*>", Pattern.CASE_INSENSITIVE);

    /** {@code html} with {@link #SCRIPT} ahead of every script of its own. */
    static String inject(String html) {
        Matcher head = HEAD_TAG.matcher(html);
        if (head.find()) return html.substring(0, head.end()) + SCRIPT + html.substring(head.end());
        // Ahead of the doctype the document would render in quirks mode.
        Matcher doctype = DOCTYPE.matcher(html);
        if (doctype.lookingAt()) return html.substring(0, doctype.end()) + SCRIPT + html.substring(doctype.end());
        return SCRIPT + html;
    }
}
