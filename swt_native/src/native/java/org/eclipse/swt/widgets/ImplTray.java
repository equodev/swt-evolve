package org.eclipse.swt.widgets;

import java.util.Arrays;
import org.eclipse.swt.*;

public interface ImplTray extends ImplWidget {

    int _itemCount();

    TrayItem[] _items();
}
