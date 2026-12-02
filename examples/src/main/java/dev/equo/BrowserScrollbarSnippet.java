package dev.equo;

import dev.equo.swt.Config;
import dev.equo.swt.ConfigFlags;
import org.eclipse.swt.SWT;
import org.eclipse.swt.browser.Browser;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;

/**
 * A Browser whose document is taller and wider than the Browser, in the dark theme: its scroll bars
 * should look like the application's own, a thin rounded thumb in the theme's colours with no arrow
 * buttons, not the web engine's default bars. "Switch theme" swaps light and dark while the page is
 * shown: its scroll bars should follow.
 *
 * <p>Pass {@code light} as the first argument to start in the light theme.
 */
public class BrowserScrollbarSnippet {

    public static void main(String[] args) {
        System.setProperty("swt.evolve.force_theme", args.length > 0 ? args[0] : "dark");
        Config.useEquo(Browser.class);
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Browser scroll bars");
        shell.setLayout(new GridLayout(1, false));

        Button switchTheme = new Button(shell, SWT.PUSH);
        switchTheme.setText("Switch theme");
        switchTheme.addListener(SWT.Selection, e -> {
            ConfigFlags flags = Config.getConfigFlags().copy();
            flags.force_theme = "dark".equals(flags.force_theme) ? "light" : "dark";
            Config.setConfigFlags(flags);
        });

        Browser browser = new Browser(shell, SWT.NONE);
        browser.setLayoutData(new GridData(SWT.FILL, SWT.FILL, true, true));
        StringBuilder html = new StringBuilder("<html><head><title>Scroll bars</title></head>"
                + "<body style='font:14px sans-serif'><div style='width:900px'>");
        for (int i = 1; i <= 80; i++) html.append("<p>Row ").append(i).append("</p>");
        html.append("</div></body></html>");
        browser.setText(html.toString());

        shell.setSize(600, 400);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }
}
