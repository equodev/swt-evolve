package dev.equo.internal;

import org.eclipse.swt.SWT;
import org.eclipse.swt.graphics.Color;
import org.eclipse.swt.graphics.GC;
import org.eclipse.swt.graphics.Image;
import org.eclipse.swt.graphics.Rectangle;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.layout.GridData;
import org.eclipse.swt.layout.GridLayout;
import org.eclipse.swt.layout.RowData;
import org.eclipse.swt.layout.RowLayout;
import org.eclipse.swt.widgets.Canvas;
import org.eclipse.swt.widgets.Composite;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.ui.forms.HyperlinkGroup;
import org.eclipse.ui.forms.IFormColors;
import org.eclipse.ui.forms.widgets.FormText;
import org.eclipse.ui.forms.widgets.FormToolkit;
import org.eclipse.ui.forms.widgets.ImageHyperlink;
import org.eclipse.ui.forms.widgets.ScrolledForm;
import org.eclipse.ui.forms.widgets.Section;
import org.eclipse.ui.forms.widgets.TableWrapData;
import org.eclipse.ui.forms.widgets.TableWrapLayout;

/**
 * A Forms page as Eclipse's Help view builds one: a row of page links with their own
 * {@link HyperlinkGroup}, and a {@link Section} whose client holds a {@link FormText} with links. Below
 * it, a Canvas painted through an off-screen Image, as FormText did in older Eclipse Forms. Every
 * control is then given a white background and a black foreground of the application's own. With the
 * Section, FormText and hyperlinks listed as themed, the whole page follows a dark theme, the content
 * drawn on the off-screen Image included, and the links keep their hue.
 *
 * <pre>
 * ./gradlew :swt-evolve:examples:runWebExample -PwebOnly=true -PmainClass=dev.equo.internal.FormsDarkThemeSnippet -Dswt.evolve.force_theme=dark -Dswt.evolve.disable_swt_canvas_colors_org.eclipse.ui.forms.widgets.Section=true -Dswt.evolve.disable_swt_canvas_colors_org.eclipse.ui.forms.widgets.FormText=true -Dswt.evolve.disable_swt_canvas_colors_org.eclipse.ui.forms.widgets.AbstractHyperlink=true
 * </pre>
 */
public class FormsDarkThemeSnippet {

    private static final String TEXT = "<form>"
            + "<p>This page lists the tasks available in the current view. Start with one of these:</p>"
            + "<li style=\"text\" bindent=\"0\" indent=\"0\"><a href=\"create\">Create a project</a></li>"
            + "<li style=\"text\" bindent=\"0\" indent=\"0\"><a href=\"import\">Import existing files</a></li>"
            + "<li style=\"text\" bindent=\"0\" indent=\"0\"><a href=\"recent\">Open a recent file</a></li>"
            + "</form>";

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("Forms page");
        shell.setLayout(new FillLayout());

        FormToolkit toolkit = new FormToolkit(display);
        toolkit.getColors().initializeSectionToolBarColors();
        ScrolledForm form = toolkit.createScrolledForm(shell);
        toolkit.decorateFormHeading(form.getForm());
        Composite body = form.getBody();
        body.setLayout(new GridLayout());

        Composite pages = toolkit.createComposite(body);
        pages.setBackgroundMode(SWT.INHERIT_DEFAULT);
        pages.setLayoutData(new GridData(GridData.FILL_HORIZONTAL));
        pages.setLayout(new GridLayout());
        Composite links = new Composite(pages, SWT.NULL);
        links.setLayoutData(new GridData(GridData.FILL_BOTH));
        links.setLayout(new RowLayout());
        HyperlinkGroup group = new HyperlinkGroup(display);
        for (String page : new String[] {"Overview", "Contents", "Search", "Bookmarks"}) {
            ImageHyperlink link = new ImageHyperlink(links, SWT.WRAP);
            toolkit.adapt(link, true, true);
            link.setText(page);
            link.setBackground(null);
            group.add(link);
            link.setLayoutData(new RowData());
        }

        Section section = toolkit.createSection(body, Section.EXPANDED);
        section.setLayoutData(new GridData(GridData.FILL_HORIZONTAL));
        Composite container = toolkit.createComposite(section);
        section.setClient(container);
        container.setLayout(new TableWrapLayout());
        FormText text = toolkit.createFormText(container, false);
        text.setWhitespaceNormalized(false);
        text.setLayoutData(new TableWrapData(TableWrapData.FILL_GRAB));
        text.setColor(IFormColors.TITLE, toolkit.getColors().getColor(IFormColors.TITLE));
        text.setText(TEXT, true, false);

        Canvas buffered = new Canvas(container, SWT.NONE);
        toolkit.adapt(buffered);
        TableWrapData bufferedData = new TableWrapData(TableWrapData.FILL_GRAB);
        bufferedData.heightHint = 40;
        buffered.setLayoutData(bufferedData);
        buffered.addPaintListener(e -> {
            Rectangle area = buffered.getClientArea();
            if (area.width <= 0 || area.height <= 0) return;
            Image image = new Image(display, area.width, area.height);
            GC gc = new GC(image, e.gc.getStyle());
            gc.setForeground(buffered.getForeground());
            gc.setBackground(buffered.getBackground());
            gc.setFont(buffered.getFont());
            gc.fillRectangle(0, 0, area.width, area.height);
            gc.drawText("Painted through new Image(display, w, h) and a GC on it", 4, 4, true);
            gc.dispose();
            e.gc.drawImage(image, 0, 0);
            image.dispose();
        });

        Color white = new Color(display, 255, 255, 255);
        Color black = new Color(display, 0, 0, 0);
        colour(form, white, black);

        shell.setSize(420, 360);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        toolkit.dispose();
        display.dispose();
    }

    private static void colour(Control c, Color background, Color foreground) {
        // A page link keeps the null background the Help view gives it, and shows its row's.
        if (!(c instanceof ImageHyperlink)) c.setBackground(background);
        c.setForeground(foreground);
        if (c instanceof Composite) {
            for (Control child : ((Composite) c).getChildren()) colour(child, background, foreground);
        }
    }
}
