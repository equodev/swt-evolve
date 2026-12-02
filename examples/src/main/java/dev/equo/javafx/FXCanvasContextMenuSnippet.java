package dev.equo.javafx;

import javafx.embed.swt.FXCanvas;
import javafx.geometry.Insets;
import javafx.geometry.Pos;
import javafx.scene.Scene;
import javafx.scene.control.ComboBox;
import javafx.scene.control.ContextMenu;
import javafx.scene.control.Label;
import javafx.scene.control.MenuItem;
import javafx.scene.input.MouseButton;
import javafx.scene.layout.VBox;
import org.eclipse.swt.SWT;
import org.eclipse.swt.layout.FillLayout;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Shell;

/**
 * JavaFX pop-ups inside an {@link FXCanvas}: a ComboBox, and a label whose secondary click shows a
 * ContextMenu from its mouse handler. Each pop-up opens a window of its own; prints the thread that
 * opened it.
 */
public class FXCanvasContextMenuSnippet {

    public static void main(String[] args) {
        Display display = new Display();
        Shell shell = new Shell(display);
        shell.setText("FXCanvasContextMenuSnippet");
        shell.setLayout(new FillLayout());
        FXCanvas canvas = new FXCanvas(shell, SWT.NONE);
        canvas.setScene(createScene());
        shell.setSize(420, 260);
        shell.open();
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) {
                display.sleep();
            }
        }
        display.dispose();
    }

    private static Scene createScene() {
        ComboBox<String> frequency = new ComboBox<>();
        frequency.getItems().addAll("32 MHz", "16 MHz", "8 MHz");
        frequency.getSelectionModel().select(0);
        frequency.setOnShowing(e -> System.out.println("combo showing on " + Thread.currentThread().getName()));
        frequency.valueProperty().addListener((o, was, now) -> System.out.println("combo value " + now));

        Label pin = new Label("P500: right-click me");
        pin.setStyle("-fx-padding: 12; -fx-border-color: #4a6fa5; -fx-font-size: 16;");
        MenuItem item = new MenuItem("Set function: GPIO");
        item.setOnAction(e -> pin.setText("P500: GPIO"));
        ContextMenu menu = new ContextMenu(item);
        pin.setOnMouseClicked(e -> {
            if (e.getButton() == MouseButton.SECONDARY) {
                System.out.println("context menu show on " + Thread.currentThread().getName());
                menu.show(pin, e.getScreenX(), e.getScreenY());
            }
        });

        VBox root = new VBox(16, frequency, pin);
        root.setAlignment(Pos.CENTER);
        root.setPadding(new Insets(24));
        return new Scene(root);
    }
}
