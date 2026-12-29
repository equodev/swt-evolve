// An icon key whose name has no drawing of its own, but whose meaning matches an icon the pack has,
// gets that icon: `icon://IMG_ADDITEM` is named `additem` and shows `add`.

import 'dart:ui' show Size;

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:swtflutter/src/impl/assets_manager.dart';
import 'package:swtflutter/src/impl/config_flags.dart';
import 'package:swtflutter/src/impl/widget_config.dart';

const _aliases = {
  'additem': 'add',
  'removeitem': 'minus',
  'question_mark': 'question',
  'lock_closed': 'lock',
  'tick': 'check',
  'ok': 'check',
  'checkbox_unchecked': 'uncheck',
  'disk': 'save',
  'telephone': 'phone',
  'mobilephone': 'phone',
  'star_empty': 'star_border',
  'next': 'next_nav',
  'previous': 'prev_nav',
  'gear': 'settings',
  'link': 'link_obj',
  'mail': 'email',
  'bell': 'notifications',
  'printer': 'print_edit',
  'document': 'file_obj',
  'cart': 'shopping_cart',
  'import': 'import_co',
};

/// Lookup names (`icon://IMG_FOO` is `foo`) of a desktop app's icon keys; each shows a pack
/// icon. The app's brand logo is left out: it keeps the app's own bitmap.
const _appIconKeys = [
  'add', 'achtung', 'additem', 'adressetikette', 'arrowdown', 'arrowdowntorect', 'arrowup',
  'arrowstop', 'arrowstop_wo_shadow', 'ausrufez', 'ausrufez_rot', 'baggage_cart_box',
  'bell_exclamation', 'bomb', 'book', 'bookmark_pencil', 'bullet_green', 'bullet_grey',
  'bullet_red', 'bullet_yellow', 'calendar', 'cards', 'chart_curve', 'clear', 'clipboard',
  'comment_add', 'contact_detail', 'delete', 'disk', 'drawer', 'drawer_arrow', 'edit',
  'edit_done', 'edit_abort', 'empty_transparent', 'export', 'eye_wo_shadow', 'fax', 'fehler',
  'filter', 'frau', 'gofurther', 'group', 'home', 'import', 'link', 'lock_closed',
  'lock_closed_yellow', 'lock_closed_green', 'lock_closed_grey', 'lock_open', 'lock_co', 'mail',
  'mail_send', 'mann', 'mobilephone', 'money', 'movetolowerlist', 'movetoupperlist', 'network',
  'new', 'next', 'next_wo_shadow', 'ok', 'organisation', 'organisation_add', 'patientetikette',
  'pencil_8px', 'person', 'person_add', 'person_grey', 'person_ok', 'perspective_articles',
  'perspective_bbs', 'perspective_bills', 'perspective_contacts', 'perspective_kons',
  'perspective_leistungen', 'perspective_letters', 'perspective_orders', 'perspective_reminders',
  'pill', 'pill_exclamation_wo_shadow', 'pills', 'previous', 'printer', 'printer_big',
  'print_fix', 'print_reserve', 'print_symptomatic', 'refresh', 'removeitem', 'telephone',
  'tick', 'undo', 'versionedetikette', 'vip', 'vip_overlay', 'web', 'wizard', 'document_convert',
  'document_pdf', 'document_text', 'document_add', 'document_write', 'document_remove',
  'document_stack', 'document_stand_up', 'document', 'menubar', 'toolbar', 'bill',
  'view_work_incapable', 'view_consultation_detail', 'view_laboratory', 'view_patient_detail',
  'view_recipes', 'recipe_fix', 'recipe_reserve', 'recipe_symptomatic', 'database', 'conflict',
  'question_mark', 'flag_at', 'flag_de', 'flag_ch', 'flag_it', 'flag_fr', 'flag_fl',
  'category_group', 'syringe', 'blocks_small', 'sync', 'star', 'star_empty', 'stop', 'covercard',
  'copy', 'user_silhouette', 'table', 'node', 'nw_status', 'gear', 'checkbox',
  'checkbox_unchecked', 'doc_stand', 'doc_sys', 'jar', 'fix_medi', 'reserve_medi',
  'symptom_medi', 'need_medi', 'wiz_day', 'sort_star', 'data', 'balance_edit', 'cart', 'folder',
  'counter_stop', 'user_idle', 'system_monitor', 'sort_date_descending', 'sort_date',
  'nobilling', 'hand', 'clock', 'task', 'scanner', 'scanner_barcode', 'inbox', 'outbox',
  'server_pencil', '2e',
];

/// The same app's image files, reached by path (view and perspective icons, images its code loads
/// from its bundle): each shows a pack icon. Brand logos are left out.
const _appIconFiles = [
  '2E_icon.png', '8_em_pencil.png', 'abfall.png',
  'achtung.ico', 'add.gif', 'address-book-new-2.png', 'address_book.png', 'adressetikette.ico',
  'agenda.ico', 'arrow-stop.png', 'arrow-stop_woShadow.png', 'arrow_down.png',
  'arrow_down_to_rect.png', 'arrow_next.png', 'arrow_prev.png', 'arrow_up.png',
  'arrow_wo_shadow.png', 'artikel_perspective', 'arztkoffer.ico', 'at.png', 'attach.png',
  'auf.png', 'auf_view.ico', 'auftragsetikette.ico', 'ausrufez_rot.ico', 'ausrufezeichen.png',
  'ausrufezeichen_rot.ico', 'baggage-cart-box.png', 'balance-edit.png', 'basket.png',
  'bbs_perspective', 'bell.png', 'bell_exclamation.png', 'bestell_perspective', 'bestellen.gif',
  'bigprinter.png', 'block-small.png', 'bomb.png', 'book.png', 'book_open.png',
  'book_open_view.png', 'bookmark--pencil.png', 'box_label.png', 'brief2.ico',
  'briefe_perspective', 'buch.png', 'bulletGreen.png', 'bulletGrey.png', 'bulletRed.png',
  'bulletYellow.png', 'calendar.png', 'calendar_day.png', 'calendar_view_day.png', 'cards.png',
  'cart.png', 'category-group.png', 'ch.png', 'chart_curve.png', 'checkbox-unchecked.png',
  'checkbox.png', 'clipboard.png', 'clock.png', 'coins.png', 'collapseall.png', 'comment_add.png',
  'conflict.png', 'consult_view.png', 'contact_perspective', 'copy_edit.png', 'counter-stop.png',
  'covercard.png', 'cross_small.png', 'cut_edit.png', 'database.png', 'daten.gif', 'dayview.png',
  'de.png', 'delete.png', 'delete_edit.png', 'diskette.png', 'documennt-sys.png',
  'document-convert.png', 'document-copy.png', 'document-stand.png', 'document-stand_up.png',
  'document-sys.png', 'document.png', 'documentStack.png', 'document__minus.png',
  'document__pencil.png', 'document__plus.png', 'document_new.png', 'document_stack.png',
  'document_text.png', 'documents_stack.png', 'documents_text.png', 'dokument.gif',
  'drawer--arrow.png', 'drawer.png', 'drucker.ico', 'edit.png', 'edit_abort.png', 'edit_done.png',
  'emblem-symbolic-link-2.png', 'emptyTransparent.png', 'expandall.png', 'export.ico',
  'export_2.ico', 'export_wiz.png', 'eye_wo_shadow.png', 'face-monkey-2.png', 'factory.png',
  'fax.gif', 'fehler.ico', 'filter_ps.png', 'fix.png', 'fl.png', 'folder.png', 'fr.png',
  'frau.png', 'gear.png', 'gofurther.png', 'group.png', 'hand.png', 'help.gif',
  'help_contents.png', 'help_search.png', 'home.png', 'import.gif', 'import_wiz.png',
  'inbox_into.png', 'information.png', 'internal_browser.png', 'it.png', 'jar.png',
  'kons_perspective', 'kontakt_perspective.png', 'kontaktdetail.png', 'kontaktdetail_view.png',
  'kontakte_view.png', 'labor_view.png', 'leistung.png', 'leistung_perspective', 'link.png',
  'lock_co.png', 'mail-send.png', 'mail.png', 'mann.png', 'menubar.ico', 'minus.ico',
  'mobilephone.png', 'money.png', 'moveToLowerList.png', 'moveToUpperList.png', 'need.png',
  'network-status.png', 'netzwerk.ico', 'new.png', 'new_persp.png', 'new_wiz.gif',
  'nobillinng.png', 'node.png', 'ok.ico', 'organisationAdd.png', 'outbox_into.png',
  'outline_co.png', 'page_copy.png', 'page_green.png', 'page_pdf.png', 'page_red.png',
  'paste_edit.png', 'patientdetail_view.png', 'patientenetikette.png', 'person.ico',
  'personAdd.png', 'personGrey.png', 'personal.png', 'personen.png', 'personok.ico',
  'pill--exclamation_wo_shadow.png', 'pill.png', 'pills.png', 'platzhalter.gif', 'print_edit.png',
  'print_fix.png', 'print_reserve.png', 'print_symptomatic.png', 'printer.png', 'prop_ps.png',
  'question.png', 'reagensask.ico', 'rechnung.gif', 'rechnung_perspective', 'rechnungen.ico',
  'redo_edit.png', 'refresh.png', 'refresh_nav.png', 'reminder_perspective', 'report.png',
  'reserve.png', 'rezept_fix.png', 'rezept_reserve.png', 'rezept_symptomatic.png',
  'rezept_view.png', 'save_edit.png', 'saveall_edit.png', 'saveas_edit.png', 'scanner-barcode.png',
  'scanner.png', 'schlos_zu_grey.png', 'schloss_offen.png', 'schloss_zu.png',
  'schloss_zu_green.png', 'schloss_zu_grey.png', 'schloss_zu_yellow.png', 'script_code.png',
  'search.png', 'server--pencil.png', 'sort-date-descending.png', 'sort-date.png', 'sort-star.png',
  'star-empty.png', 'star.png', 'stethoskop.gif', 'stop.png', 'symptom.png', 'synced.png',
  'syringe.png', 'system-search-3.png', 'table.png', 'tafel.jpg', 'task.png', 'telephone.png',
  'tick.png', 'toolbar.ico', 'undo.png', 'undo_edit.png', 'user-idle-16x16.png',
  'user-silhouette.png', 'utilities-system-monitor-6.png', 'vip.png', 'vip_overlay.png', 'web.png',
  'wiz_day.png', 'wizard.ico',
];

/// An IDE plugin set's image files (explorer, dashboard, wizard and view icons its bundles load by
/// path): each shows a pack icon in the set's style. Brand logos, overlays and animation frames
/// are left out.
const _idePluginIconFiles = [
  'add_target.png', 'add_target_disabled.png', 'advice_obj.gif', 'advises_obj.gif',
  'after_advice_obj.gif', 'alias_obj.gif', 'aop_config_obj.gif', 'around_advice_obj.gif',
  'arrow_obj.gif', 'aspect_obj.gif', 'bean_obj.gif', 'beanref_obj.gif', 'before_advice_obj.gif',
  'bracket.svg', 'callhierarchy-incoming.svg', 'cheatsheet_task.gif', 'check_greyedout.png',
  'circuit-board.svg', 'close_hot.gif', 'cloud-inactive.png', 'cloud-ready.png', 'cloud_obj.png',
  'coffee.svg', 'collection_obj.gif', 'configset_obj.gif', 'configure.png', 'constant_obj.gif',
  'constructor_obj.gif', 'container_debugging.png', 'container_paused.png',
  'container_started.png', 'container_stopped.png', 'content_assist_separator_obj.gif',
  'context_obj.gif', 'debug-breakpoint-data-unverified.svg', 'debug-disconnect.svg',
  'debug-on-cloud.png', 'delete_app.png', 'delete_app_disabled.png', 'description_obj.gif',
  'download.png', 'ejb_obj.gif', 'event.png', 'feed.png', 'file-binary.svg', 'generic_editor.png',
  'globe.svg', 'image_debugging.png', 'image_paused.png', 'image_started.png',
  'image_stopped.png', 'import_obj.gif', 'introduction_obj.gif', 'jms_obj.gif', 'key_obj.gif',
  'layers.svg', 'library.svg', 'light-bulb-disabled.png', 'light-bulb.png', 'lightbulb.svg',
  'list_obj.gif', 'live-beans-graph.png', 'map_obj.gif', 'method_override_obj.gif',
  'namespace.png', 'namespace_bean_obj.gif', 'namespace_component_obj.gif',
  'new_ajdt_project.gif', 'new_java_project.gif', 'new_roo_project.png', 'new_spring_project.gif',
  'new_template_project.png', 'new_template_project_obj.png', 'newconfig_wiz.gif', 'news.png',
  'next_error_nav.gif', 'open_bean_obj.gif', 'open_browser_disabled.gif', 'open_console.png',
  'open_console_disabled.png', 'pointcut_obj.gif', 'prev.gif', 'prev_error_nav.gif',
  'priority-1.png', 'project_obj.gif', 'property_obj.gif', 'property_path_obj.gif', 'rebug.png',
  'rebug_disabled.png', 'record.svg', 'remove_target.png', 'remove_target_disabled.png',
  'report-bug.gif', 'request_mapping_obj.gif', 'research.png', 'restart.png',
  'restart_disabled.png', 'resume.gif', 'resumed.gif', 'rs_crashed.gif', 'rs_debugging.png',
  'rs_flapping.gif', 'rs_inactive.png', 'rs_paused.png', 'rs_running.png', 'rs_unknown.gif',
  'rss.png', 'rss_configure.png', 'run-on-cloud.png', 'script_obj.gif', 'selectmanifest.gif',
  'service-inactive.png', 'service.png', 'show_line_numbers.png', 'stop_disabled.png',
  'suspend.gif', 'suspend_disabled.gif', 'symbol-class.svg', 'symbol-field.svg',
  'symbol-interface.svg', 'symbol-method.svg', 'symbol-property.svg', 'symbol-value.svg',
  'target.svg', 'term_restart_disabled.png', 'text-size.svg', 'tutorials.png', 'tx_obj.gif',
  'update_password.png', 'value_obj.gif', 'verified.svg', 'virtual_folder_obj.gif', 'webinar.png',
  'xmlfile.gif', 'xsd_obj.gif', 'zap.svg',
];

/// A trace viewer's image files (its views, charts, toolbars, tracing sessions and targets, and the
/// platform plugins it bundles): each shows a pack icon in the set's style. Brand logos, overlays,
/// cursor masks and @2x/@4x variants are left out.
const _traceViewerIconFiles = [
  'add-context.gif', 'add_bookmark.gif', 'add_button.gif', 'add_obj.gif', 'addchild_button.gif',
  'addmany_button.gif', 'addnext_button.gif', 'addtoworkset.svg', 'analysis.png',
  'analysisprovider_obj.gif', 'arraypartition_obj.gif', 'arrow_up.bmp', 'backward_nav.gif',
  'barchart.png', 'binaries_obj.gif', 'binary_mapping_file.gif', 'bkmrk_nav.svg', 'bkmrk_tsk.svg',
  'block_selection_mode.svg', 'bookmark_obj.png', 'bp_label.svg', 'breakpoint_view.svg',
  'brkp_grp.svg', 'brkp_grp4.svg', 'brkp_obj.svg', 'brkp_type.svg', 'btf.png', 'bullet.gif',
  'callgraph.png', 'callstack.png', 'callstack_view.gif', 'channel.gif', 'channel_disabled.gif',
  'cheatsheet_task.svg', 'cheatsheet_view.svg', 'class.gif', 'classobject_obj.gif', 'clear.gif',
  'collapse_all.gif', 'collapseall.svg', 'collapsed_obj.gif', 'colors_view.gif', 'comment_obj.gif',
  'compare_view.svg', 'connect.gif', 'connection.gif', 'connection_node.gif', 'console_view.svg',
  'constrainon.gif', 'contextswitch.png', 'control_flow_view.gif', 'control_view.gif',
  'copy_edit.svg', 'copy_edit_co.svg', 'counter.png', 'cpu-usage.png', 'cpuusage.png',
  'cpyqual_menu.svg', 'critical-path.png', 'customparser_wizard.gif', 'cut_edit.svg',
  'debug_exc.svg', 'debug_persp.svg', 'debug_view.svg', 'debuglast_co.svg', 'debugt_obj.gif',
  'delete.gif', 'delete_button.gif', 'delete_edit.svg', 'delete_trace.gif', 'density.png',
  'disable.gif', 'disable_event.gif', 'disabled_co.svg', 'disconnect.gif', 'disconnect_co.svg',
  'display_selected_mb.svg', 'domain.gif', 'down_button.gif', 'drop_to_frame.svg', 'edit.gif',
  'element_icon.gif', 'enable.gif', 'enable_event.gif', 'enabled_co.svg', 'error_log.svg',
  'event_disabled.gif', 'event_enabled.gif', 'eventmatching.png', 'events_view.gif',
  'expand_all.gif', 'expandall.svg', 'experiment.gif', 'export.gif', 'export_brkpts.svg',
  'export_button.png', 'export_config_obj.svg', 'export_projectset.svg', 'export_wiz.svg',
  'exportdir_wiz.svg', 'exportpref_obj.svg', 'exportzip_wiz.svg', 'external_tools.svg',
  'fetch_log_wiz.gif', 'file_obj.svg', 'filter_add.gif', 'filter_items.gif', 'filter_ps.gif',
  'filters_view.gif', 'flame.png', 'fldr_obj.svg', 'follow_arrow_bwd.gif', 'follow_arrow_fwd.gif',
  'forward_nav.gif', 'funcdensity.png', 'gantt.png', 'ganttxml.png', 'garland16.png',
  'generic_editor.svg', 'gotoobj_tsk.svg', 'gotopage_menu.gif', 'group_by.gif',
  'header_complete.svg', 'header_priority.svg', 'help.gif', 'help_button.gif', 'help_contents.svg',
  'help_search.svg', 'help_view.svg', 'hide.gif', 'hide_arrows.gif', 'hide_empty_rows.png',
  'hide_lost_events.gif', 'hierarchy.gif', 'histogram.gif', 'history_view.svg', 'hunk_obj.svg',
  'ignoreprefs.svg', 'import.gif', 'import_brkpts.svg', 'import_button.png',
  'import_config_obj.svg', 'import_projectset.svg', 'import_trace.gif', 'import_wiz.svg',
  'importdir_wiz.svg', 'importpref_obj.svg', 'importzip_wiz.svg', 'index_co.svg', 'inst_ptr.svg',
  'inst_ptr_top.svg', 'install-handler.png', 'internal_browser.svg', 'ioanalysis.png', 'iu_obj.svg',
  'iu_update_obj.svg', 'jar_obj.svg', 'keyspref_obj.svg', 'last_edit_pos.svg', 'latency.png',
  'launchConfiguration.svg', 'lgroup_obj.svg', 'line_icon.gif', 'linechart.png', 'linechartxml.png',
  'link_ovr.gif', 'logger_disabled.gif', 'logger_enabled.gif', 'mark_occurrences.svg',
  'memory-usage.png', 'memory_view.svg', 'memoryreset_tsk.svg', 'memusage.png', 'minimap.svg',
  'module_view.svg', 'monitorexpression_tsk.svg', 'movedown_button.gif', 'moveup_button.gif',
  'nested_projects.svg', 'network.png', 'new.gif', 'new_con.svg', 'new_persp.svg',
  'new_tracing_prj.gif', 'new_untitled_text_file.svg', 'new_view.png', 'new_wiz.svg', 'new_xml.gif',
  'newfile_wiz.svg', 'newfolder_wiz.svg', 'newprj_wiz.svg', 'newSampleProject_wiz.gif',
  'next_bookmark.gif', 'next_edit_pos.svg', 'next_event.gif', 'next_item.gif', 'next_menu.gif',
  'next_nav.svg', 'node_end.gif', 'node_obj.gif', 'node_start.gif', 'ok_tbl.gif',
  'onboarding_resource_persp.png', 'open.gif', 'Optimization.png', 'os_overview.png',
  'outline_co.svg', 'package_obj.gif', 'paste_edit.svg',
  'pause_trace.gif', 'pcap.png', 'pcapng.png', 'pin.svg', 'pin_view.gif', 'plus_obj.gif',
  'prev_bookmark.gif', 'prev_event.gif', 'prev_item.gif', 'prev_menu.gif', 'prev_nav.svg',
  'print_edit.svg', 'prj_obj.svg', 'problems_view.svg', 'process_obj.gif', 'profile.gif',
  'profile_exc.svg', 'project_view.gif', 'prop_ps.svg', 'providers.gif', 'pview.svg',
  'readwrite_obj.svg', 'redo_edit.svg', 'refresh.gif', 'refresh_nav.svg', 'register_view.svg',
  'rem_all_co.svg', 'rem_all_triggers.svg', 'rem_co.svg', 'remove.gif', 'remove_bookmark.gif',
  'removefromworkset.svg', 'removememory_tsk.svg', 'rename.gif', 'resource_persp.svg',
  'resources_view.gif', 'resume_co.svg', 'rldgrmr.gif', 'run_exc.svg', 'runlast_co.svg',
  'runtime.gif', 'runtoline_co.svg', 'save_button.gif', 'save_edit.svg', 'saveall_edit.svg',
  'saveas_edit.svg', 'scatter.png', 'scatterchart.png', 'search.svg', 'search_match.gif',
  'search_match_bookmark.gif', 'search_menu.gif', 'search_seqdiag_menu.gif', 'searchm_obj.svg',
  'searchres.svg', 'segment_edit.svg', 'select_all.svg', 'select_menu.gif',
  'sequencediagram_view.gif', 'session_active.gif', 'session_destroyed.gif', 'session_inactive.gif',
  'sessions.gif', 'set_trace_type.gif', 'shift_l_edit.gif', 'shift_r_edit.gif',
  'show_hist_traces.gif', 'show_legend.gif', 'show_whitespace_chars.svg', 'sigma.gif',
  'sinfocenter_obj.svg', 'skip_brkp.svg', 'slocalhelp_obj.svg', 'snapshot.gif', 'sort_alpha.gif',
  'sort_alpha_rev.gif', 'sort_num.gif', 'sort_num_rev.gif', 'sort_time.gif', 'sort_time_rev.gif',
  'split_horizontal.svg', 'split_vertical.svg', 'start_trace.gif', 'statistics.png',
  'statistics_view.gif', 'stckframe_obj.svg', 'stepbystep_co.svg', 'stepinto_co.svg',
  'stepover_co.svg', 'stepreturn_co.svg', 'stop_trace.gif', 'stream_list_view.gif',
  'suspend_co.svg', 'sweb_obj.svg', 'swslatency.png', 'synced.svg', 'synch_participants.svg',
  'synch_synch.svg', 'systemcalls.png', 'tag-generic.gif', 'tag-macro.gif', 'target_add.gif',
  'target_connected.gif', 'target_delete.gif', 'target_disconnected.gif', 'targets.gif',
  'tasks_tsk.svg', 'terminate_all_co.svg', 'terminate_co.svg', 'text_mapping_file.gif',
  'thread_obj.gif', 'threads.png', 'timechart_view.gif', 'toggledetailpane_co.svg', 'toLower.svg',
  'toUpper.svg', 'trace.gif', 'trace_group.gif', 'trace_import_wiz.png',
  'tracing_pers.gif', 'tree_explorer.svg', 'tsearch_obj.svg', 'undo_edit.svg',
  'unknown_parser.gif', 'unpinned_view.gif', 'up_button.gif',
  'var_cntnt_prvdr.svg', 'variable_view.svg', 'watch_exp.svg', 'watchlist_view.svg',
  'welcome16.svg', 'welcome_editor.svg', 'wordwrap.svg', 'workingsets.svg', 'workset.svg',
  'workspace_obj.svg', 'xml_perspective.gif', 'xmldoc.gif', 'zoomIn.svg', 'zoomin_nav.gif',
  'zoomin_obj.bmp', 'zoomOut.svg', 'zoomout_nav.gif', 'zoomout_obj.bmp',
];

/// An embedded-development IDE's image files (its C/C++ project explorer, debug and trace views,
/// peripheral configurators, panel designer, source control, help, install and toolbars): each shows a pack icon in the set's
/// style. Brand logos, chip-family badges and overlays are left out.
const _embeddedIdeIconFiles = [
  'abspath_obj.gif', 'accept_10x7.png', 'accept_dark_10x7.png', 'acquisition.gif',
  'acquisition_setting.png', 'action-buildconfig.gif', 'action-deleteconfig.gif',
  'action-editconfig.gif', 'action-newconfig.gif', 'actual_size.png', 'Add.png',
  'addbkmrk_co.png', 'addDisable.png', 'addrbrkpd_obj.gif', 'addrbrkp_obj.gif',
  'address-list.gif', 'address_warning.gif', 'add_all.png', 'add_bug.gif', 'add_component.png',
  'add_files.png', 'add_files_small.gif', 'add_new_breakpoint.png', 'agent.gif', 'ai_16x16.png',
  'allocate.png', 'allocate_disable.png', 'alltopics_co.png', 'all_instances.gif',
  'all_references.gif', 'andgate16.png', 'andgate24.png', 'annotate.png', 'annotated-tag.png',
  'Annotation.gif', 'application.png', 'apply_to_target.gif', 'archives_obj.gif',
  'arguments_tab.gif', 'array.png', 'array@2.png', 'arrow-down-bracket.png',
  'arrow-up-bracket.png', 'arrow.png', 'arrow_bottom.gif', 'arrow_colapse.bmp',
  'arrow_right_from_square_bracket_16x16.png', 'arrow_right_from_square_bracket_dark_16x16.png',
  'arrow_top.gif', 'arrow_white.gif', 'artifact.gif', 'artifactBinary.gif',
  'artifactBinaryDamaged.gif', 'artifactFeature.gif', 'artifactFeatureDamaged.gif',
  'artifactPlugin.gif', 'artifactPluginDamaged.gif', 'artifact_repo_obj.png', 'ar_obj.gif',
  'asm_resource_obj.gif', 'assume_unchanged.png', 'attibute.gif', 'author.png',
  'automaticOrientation.png', 'auto_refresh_co.gif', 'BackgroundImageOptionButton.gif',
  'BackgroundImageStretchOptionButton.gif', 'banner-discovery.png', 'bat.png', 'binaries_icn.gif',
  'bin_obj.gif', 'blue_bug.gif', 'board.png', 'board_grey.png', 'bookmarks_view.png',
  'bookmark_bug.gif', 'boolean.png', 'branchcover.gif', 'branches_obj.png', 'branch_obj.png',
  'breakpoint.gif', 'breakpoint_active.gif', 'breakpoint_disabled.gif',
  'bring_console_to_top_on_build.png', 'build.png', 'build2_24.png', 'build2_hot_24.png',
  'buildconsole.gif', 'builder.png', 'build_configs.gif', 'Build_file.png', 'build_menu.gif',
  'build_settings.gif', 'build_tab.png', 'builtin_func.png', 'built_in.gif', 'bundlePool.gif',
  'bundlePoolDamaged.gif', 'bus.gif', 'buttonDown.png', 'buttonUp.png', 'c.png', 'calculator.png',
  'capability.gif', 'case_sensitive.png', 'casttotype_co.gif', 'catalogEntry.gif',
  'catalog_entry.gif', 'cbrowsing_pers.gif', 'cdatasection.gif', 'cdeclaration_obj.gif',
  'cfile_obj.png', 'cfldr_obj.png', 'changelog_obj.gif', 'change_reg_value_co.gif',
  'chart_icon.png', 'checkAll.gif', 'checkboxnotick.png', 'checkboxnotick21.png',
  'checkboxtick.png', 'checkboxtick21.png', 'checkdisableradio.png', 'checked.png',
  'checkeddisabled.png', 'checked_disabled.png', 'checkGreen.png', 'checkradio.png',
  'check_all.png', 'cherry-pick.png', 'chierch_pers.gif', 'chm.png', 'choice.gif',
  'ch_resource_obj.gif', 'circular_buffer.png', 'classpath.png', 'clean.gif', 'clean_obj.png',
  'ClearExpression.gif', 'clear_all.gif', 'clear_resources.png', 'close_popup_dialog.png',
  'close_popup_dialog_hot.png', 'close_replace.png', 'codeassist_co.gif', 'collapse-all.gif',
  'collapseAll.png', 'collapse_expand_all.png', 'color-palette.png', 'columns.gif', 'COM.png',
  'command_small.png', 'comment.png', 'committer.png', 'commit_amend.png', 'common_co.gif',
  'compactLayout.png', 'compareVariableClipboard.png', 'complete_status.png', 'complete_task.png',
  'componentnew.png', 'componentview.png', 'component_cg.gif', 'component_fit.gif',
  'compositeRepository.png', 'composite_change.gif', 'composite_obj.png', 'concept_obj.gif',
  'config-category.gif', 'config-compiler.gif', 'config-debug.gif', 'config-librarian.gif',
  'config-linker.gif', 'config-preprocessor.gif', 'config-profile.gif', 'config-release.gif',
  'config-tool.gif', 'configuration.gif', 'ConfigWithInfo.png', 'config_category.png',
  'config_config.png', 'config_problems.png', 'conflicts.png', 'connected.png', 'console@2.png',
  'constant.png', 'constant_co.gif', 'constrainoff.gif', 'constructor.png', 'contents_view.png',
  'context.png', 'continue.png', 'ControllerKnob1_small.gif', 'convert-normal.gif',
  'core_build_tab.png', 'core_obj.gif', 'correction_add.gif', 'Countdirection.png', 'cover.gif',
  'Coverage_Function.png', 'cover_icn.gif', 'cpp.png', 'cprojects.gif', 'cproject_obj.gif',
  'createRepository.png', 'cross_probe_16x16.png', 'csearch_obj.gif', 'current_cursor.png',
  'current_step.png', 'cu_change.gif', 'cview.gif', 'cycle.png', 'c_app.png', 'c_file_obj.gif',
  'c_obj.gif', 'c_ovr.gif', 'c_pers.gif', 'c_resource_obj.gif', 'dateclock.png', 'date_mode.png',
  'dclear.gif', 'DebugConsolePanel.png', 'debugger_console.gif', 'debugger_console_select.gif',
  'debugger_console_view.png', 'debugger_tab.gif', 'debugsources_view.gif', 'debugts_obj_b.gif',
  'debugts_obj_g.gif', 'debugts_obj_r.gif', 'debugt_obj_b.gif', 'debugt_obj_g.gif',
  'debugt_obj_r.gif', 'debug_exc_green.gif', 'debug_exc_grey.gif', 'debug_icn.gif',
  'debug_java_class.png', 'debug_local_array.png', 'debug_local_object.png',
  'debug_local_variable.png', 'debug_method_return_exception.png', 'debug_method_return_null.png',
  'debug_method_return_value.png', 'debug_private_field.png', 'debug_private_final_field.png',
  'debug_protected_field.png', 'debug_protected_final_field.png', 'debug_public_field.png',
  'debug_public_final_field.png', 'decorator_warning.png', 'deco_error.gif', 'deco_warning.png',
  'decrypt.gif', 'deduction_guide_obj.gif', 'default.gif', 'defaultBoard.png',
  'defaultBoardLarger.png', 'defaultoutlinenode.gif', 'defines_co.gif', 'define_obj.gif',
  'delegateCatalog.gif', 'delegate_catalog.gif', 'Delete.png', 'deleteDisable.png',
  'delete_disable.png', 'delete_template.png', 'dependency.gif', 'devices_16x16.png',
  'dialog_16.png', 'directory_obj.gif', 'dir_anchor_obj.gif', 'dis.gif', 'disabled_trigger.png',
  'disableradio.png', 'disableRefeshOnSuspend.png', 'disassembly.gif', 'disassembly_obj.gif',
  'disassembly_view.gif', 'disconnected.png', 'disconnected_tracing.png', 'displayfilter.png',
  'displaysource.gif', 'disp_sbook.gif', 'dis_ch_callees.png', 'done_step.png',
  'download_component.png', 'do_not_show_again.png', 'dprintfd_obj.gif', 'dprintf_obj.gif',
  'dropins_pane.png', 'dtdfile.gif', 'duplicate.png', 'DynamicMavenProjectFactory.gif',
  'ease_component.png', 'Echo.png', 'EclipseProjectFactory.gif', 'EcoreModelFile.gif',
  'editable.gif', 'edit_bug.gif', 'edit_cold.png', 'edit_script.png', 'edit_template.png',
  'element_ordered_obj.gif', 'Enable.png', 'encrypt.gif', 'engine.png', 'engines.png',
  'entity.gif', 'entity_reference.gif', 'entry_obj.png', 'enum.png', 'enumfo_obj.gif',
  'enum_member.png', 'environment_tab.gif', 'EObject.gif', 'erase.png', 'errorImage.png',
  'error_stack.png', 'eventbreakpointd_obj.gif', 'eventbreakpoint_obj.gif', 'Eventpoints_16.gif',
  'Eventpoint_16.gif', 'Eventpoint_Disabled_16.gif', 'Eventpoint_Enabled_16.gif',
  'event_next.gif', 'event_prev.gif', 'evptd_obj.gif', 'evpt_obj.gif', 'evpt_view.gif',
  'example_ovr.gif', 'exclamation_mark.jpg', 'ExcludedPath.png', 'ExclusionPredicate.gif',
  'exec_view_obj.gif', 'existingFiles.gif', 'exorgate16.png', 'exorgate24.png', 'expand-all.gif',
  'Expand.png', 'expandAll.png', 'experiment_folder_ovr.png', 'explorer.gif', 'export_icon.gif',
  'export_log.gif', 'export_pack.png', 'export_pack_large.png', 'export_secure.gif',
  'export_secure_wiz.png', 'export_settings_wiz.gif', 'export_wiz_large.png', 'Expression.gif',
  'expression.png', 'ExpressionLabel1_small.png', 'expression_adapt.png', 'expression_and.png',
  'expression_count.png', 'expression_equals.png', 'expression_instanceof.png',
  'expression_iterate.png', 'expression_not.png', 'expression_or.png', 'expression_parameter.png',
  'expression_reference.png', 'expression_resolve.png', 'expression_systemtest.png',
  'expression_test.png', 'expression_with.png', 'extend_stack.gif', 'externalTriggerForBreak.png',
  'external_file.gif', 'ext_file_obj.gif', 'fail_tbl.gif', 'fail_tbl_disabled.gif', 'fetch.png',
  'field.png', 'fileFolder_obj.gif', 'filenotfound_obj.gif', 'filesyst.gif', 'filesystem.gif',
  'file_bom_16x16.png', 'file_change.gif', 'file_expand.gif', 'filterDefines.gif',
  'filterInactive.gif', 'filters.gif', 'filterSystem.gif', 'filter_apply.png',
  'filter_folder_funnel.png', 'filter_none_funnel.png', 'filter_project_funnel.png',
  'filter_ps_funnel.png', 'filter_rem.png', 'filter_resource_funnel.png', 'filter_thread.gif',
  'find_first.png', 'find_last.png', 'find_next.png', 'find_previous.png',
  'first_parent_only.png', 'fit.png', 'fitoriginal.png', 'fit_height.png', 'fit_width.png',
  'fixup-down.png', 'fixup-up.png', 'fldr_lib_obj.gif', 'fldr_sys_obj.gif', 'flipflop16.png',
  'flipflop24.png', 'folder_obj.gif', 'forbidden.png', 'fsp_zip.png', 'funbrkpd_obj.gif',
  'funbrkp_obj.gif', 'function.png', 'function_brkpt_co.gif', 'gameboard.gif', 'gauge1.gif',
  'Gauge1_small.gif', 'gauge2.gif', 'generate.png', 'GenerateReport.ico', 'gerrit_fetch.png',
  'gerrit_push.png', 'gitrepository.gif', 'global_tab.gif', 'goall_co.gif', 'goMap.gif',
  'gotoobj_tsk_disabled.png', 'goto_ccs_task.png', 'goto_prop.png', 'green_add.png',
  'green_tick.gif', 'GridLinesOptionButton.gif', 'groupedframe.png', 'grouping.png',
  'group_include.gif', 'h.png', 'hal_icon.gif', 'hardwareview.png', 'hardware_16x16.png',
  'hardware_chip.png', 'hardware_chip_grey.png', 'hash.gif', 'header_file.png', 'Help2.png',
  'helpprop_co.gif', 'help_ELCL.png', 'hfolder_obj.gif', 'hfolder_prj.gif',
  'hfolder_quote_obj.gif', 'hide_all_markers.png', 'hide_untracked.png', 'hierarchical.png',
  'highlight.png', 'horizontalOrientation.png', 'horizontal_view.png', 'hwbrkpd_obj.gif',
  'hwbrkp_obj.gif', 'h_file_obj.gif', 'icon-cloud-solo.png', 'icon-cloud-solo_x2.png',
  'Icons_16x16_Error.png', 'Icons_16x16_Information.png', 'Icons_16x16_Warning.png',
  'Icons_18x18_Error.png', 'Icons_CMP.ico', 'Icons_CodeGenerator.ico',
  'Icons_CodeGeneratorComponent.png', 'Icons_CodeGeneratorUnsupported.png', 'Icons_CodePart.ico',
  'Icons_Compiler_CCRL78.png', 'Icons_Compiler_CCRX.png', 'Icons_Component.ico',
  'Icons_ConfigProblems.png', 'Icons_CPM_ADC.ico', 'Icons_CPM_BSC.gif', 'Icons_CPM_BUS.ico',
  'Icons_CPM_CGC.ico', 'Icons_CPM_CLOCKOUT.ico', 'Icons_CPM_COM.ico', 'Icons_CPM_COMP.ico',
  'Icons_CPM_DA.ico', 'Icons_CPM_Default.ico', 'Icons_CPM_DMA.ico', 'Icons_CPM_DTC.ico',
  'Icons_CPM_ELC.ico', 'Icons_CPM_IICA.ico', 'Icons_CPM_INTC.ico', 'Icons_CPM_LCD.ico',
  'Icons_CPM_LPC.ico', 'Icons_CPM_LVD.ico', 'Icons_CPM_PCL.ico', 'Icons_CPM_PCLBUZ.ico',
  'Icons_CPM_PORT.ico', 'Icons_CPM_RTC.ico', 'Icons_CPM_RTO.ico', 'Icons_CPM_SAU.ico',
  'Icons_CPM_SG.ico', 'Icons_CPM_TAU.ico', 'Icons_CPM_TIMER.ico', 'Icons_CPM_WDT.ico',
  'Icons_ELCLComponent.png', 'Icons_ELCL_Configurator.png', 'Icons_ELCL_Configurator1.png',
  'Icons_FAAComponent.png', 'Icons_FAA_Configurator.png', 'Icons_GenerateCode.ico',
  'Icons_GenerateReport.ico', 'Icons_ImportCodePart.ico', 'Icons_IssueError.png',
  'Icons_NavigatorConfigure.ico', 'Icons_NewCodePart.ico', 'Icons_PeripheralsRoot.ico',
  'Icons_PFGComponent.png', 'Icons_PropertyView.png', 'Icons_QEComponent.png',
  'Icons_ShowDefaultSetting.png', 'Icons_SMSComponent.png', 'Icons_SMS_Configurator.png',
  'Icons_ThreeLayerArchitecture.ico', 'Icons_UnloadCodePart.png', 'Icons_UnuseComponent.png',
  'Icons_UnusedMacro.ico', 'Icons_Unuse_UnknownConfig.png', 'Icons_UsedErrorMacro.ico',
  'Icons_UsedMacro.ico', 'Icon_Add.png', 'Icon_CodeGeneratorAllocator.png', 'Icon_Condition.png',
  'Icon_DataManager.gif', 'Icon_DebugRam.png', 'icon_debug_32x32.png', 'Icon_Delete.png',
  'Icon_DeviceListView.png', 'Icon_DeviceTopView.png', 'Icon_DTCTrigger.png',
  'Icon_Duplicate.png', 'Icon_EndBranch.png', 'Icon_error.png', 'Icon_ErrorOverlap.png',
  'Icon_Export.png', 'Icon_FileXML.gif', 'icon_fit.png', 'icon_fit_original.png',
  'Icon_Import.png', 'Icon_Inuse_UnknownConfig.png', 'Icon_Loop.png', 'Icon_Next.png',
  'Icon_Operate.png', 'Icon_PackageFolder.gif', 'icon_pause_ovr.png', 'Icon_PinProjecPref.png',
  'Icon_PinView.png', 'Icon_Pluse.png', 'Icon_ProductFile.gif', 'icon_profile_32x32.png',
  'Icon_RotateCCW.png', 'Icon_RotateCW.png', 'icon_run_32x32.png', 'Icon_SaveDeviceListView.png',
  'Icon_SaveDeviceTopView.png', 'Icon_Search.png', 'icon_sort.gif', 'icon_tree_form.png',
  'Icon_UnusedConfiguration.png', 'Icon_UnusedUnknownConfig.png', 'icon_update.png',
  'Icon_UsedConfiguration.png', 'Icon_UsedUnknownConfig.png', 'Icon_Wait.png', 'Icon_ZoomIn.png',
  'Icon_ZoomOut.png', 'icu_node.gif', 'ImageElement1_small.gif', 'import-existing-project.png',
  'importcmsis.bmp', 'import_icon.gif', 'import_log.gif', 'import_prj.png',
  'import_settings_wiz.gif', 'import_wiz_large.png', 'incc_obj.gif', 'includeBrowser.gif',
  'includes_container.gif', 'InclusionPredicate.gif', 'Information.png', 'info_icon.gif',
  'inherit.gif', 'input16.png', 'input24.png', 'inputError.png', 'inputimage24.png',
  'inputWarning.png', 'insert_template.png', 'inspect_bug.gif', 'inspect_sys.gif',
  'insp_sbook.gif', 'instr_step.gif', 'interface.png', 'interface_icon.gif',
  'invalid_build_tool.png', 'IO_Find.gif', 'IO_Find_Next.png', 'IO_Find_Previous.png',
  'IO_Load_File.gif', 'IO_Lock_Refresh.gif', 'IO_Manage_Favorites.gif', 'IO_ModuleView.gif',
  'IO_Print.gif', 'IO_Refresh.gif', 'IO_RegisterView.gif', 'IO_Remove_Favorites.gif',
  'IO_Save.gif', 'IO_Select_Register.gif', 'IO_Show_Favorites.gif', 'IO_ToggleView.gif',
  'irule_obj.gif', 'itemFldBit.png', 'itemFldEnumeration.png', 'itemFldField.png',
  'itemPrfCharacteristic.png', 'itemPrfDescriptor.png', 'itemPrfProfile.png',
  'itemPrfService.png', 'iu_add.png', 'iu_disabled_patch_obj.png', 'iu_downgraded.png',
  'iu_info.png', 'iu_notadd.png', 'iu_patch_obj.png', 'iu_remove.png', 'iu_upgraded.png',
  'jar_entry.png', 'javastacktrace_console.png', 'java_applet.gif', 'java_interface.gif',
  'jdk.gif', 'jre.gif', 'jtypeassist_co_grey.png', 'jumptosource.gif', 'jump_co.gif',
  'keyword.gif', 'keyword_obj.gif', 'label16.png', 'label_obj.gif', 'launch.png',
  'launch2_24.png', 'launch2_hot_24.png', 'launch_base_blank.png', 'length_measure.gif',
  'library_file.gif', 'library_file_open.gif', 'library_syms_obj.gif', 'library_tab.gif',
  'line_brkpt_co.gif', 'link-editor.gif', 'list-add.gif', 'list-delete.gif', 'list-edit.gif',
  'list-movedown.gif', 'list-moveup.gif', 'load.png', 'load_all_symbols_co.gif',
  'load_symbols_co.gif', 'localTarget.png', 'local_deco.gif', 'local_ovr.gif',
  'local_repository.gif', 'lock_secure.png', 'LogFile.png', 'Logging.png', 'login_wiz.png',
  'log_obj.gif', 'ls_entries.gif', 'macrodef.png', 'macros_file.gif', 'macro_icon.png',
  'magnify_font.png', 'make.gif', 'makefile.gif', 'make_target.gif', 'mapentry_obj.gif',
  'mapping_obj.gif', 'marketplace32.png', 'mark_all_read.gif', 'MavenProjectFactory.gif',
  'mbs.gif', 'meBook.gif', 'memory.png', 'memorybrowser_view.gif', 'memoryusage.png',
  'memory_clear.gif', 'memory_update.gif', 'mergetool.png', 'merge_ignore_left.png',
  'merge_ignore_right.png', 'message_warning.gif', 'method.png', 'MMUView.ico',
  'MMU_Collapse.gif', 'MMU_Expand.gif', 'MMU_Lock_Refresh.gif', 'MMU_Open_New.gif',
  'MMU_Refresh.gif', 'MMU_Save.gif', 'MMU_View.png', 'ModelFile.gif', 'module.png',
  'moduleghost.bmp', 'modules.png', 'modules_explorer.png', 'modules_view.gif', 'module_icon.gif',
  'module_sf_icon.gif', 'MonitorPoint-disabled.png', 'MonitorPoint.png', 'movetobottom.png',
  'movetotop.png', 'move_marker_a_here.png', 'move_marker_b_here.png', 'move_to_line.gif',
  'move_to_line_co.gif', 'movingBox.gif', 'multi_chip.gif', 'multi_core.png', 'namespaces.gif',
  'nature_overlay.png', 'nature_overlay1.png', 'nature_overlay2.png', 'nature_overlay3.png',
  'navigate_driver.png', 'nav_backward.png', 'nav_forward.png', 'nav_go.png', 'nav_home.png',
  'nav_print.png', 'nav_refresh.png', 'nav_stop.png', 'new-project.png', 'newBook.gif',
  'newcc_app.gif', 'newcc_lib.gif', 'newcfile_wiz.gif', 'newconnect_wiz.png', 'newcprj_wiz.gif',
  'newc_app.gif', 'newc_lib.gif', 'NewEcore.gif', 'newhfile_wiz.gif', 'newlocation_wiz.png',
  'newmngcc_app.gif', 'newmngc_app.gif', 'new_branch_obj.png', 'new_exec.gif', 'new_folder.gif',
  'new_keyword.png', 'new_sbook.gif', 'new_shell.png', 'new_tag_obj.png', 'new_template.png',
  'new_value_wiz.png', 'nextCatalog.gif', 'nextCatalog_obj.gif', 'next_catalog.gif',
  'next_trace_record_nav.gif', 'node_delete.gif', 'node_new.gif', 'node_refresh.gif',
  'NoImage.png', 'non-secure.png', 'normal.png', 'notation.gif', 'note.png', 'Notes.png',
  'notification-close-active.png', 'no_assume_unchanged.png', 'nsc.png', 'nsc_co.png', 'null.png',
  'number.png', 'object.png', 'object@2.png', 'object_icon.gif', 'occurone_obj.gif',
  'offline.gif', 'ok_tbl_disabled.gif', 'OmittedTree.bmp', 'onOff.png', 'open-commit.png',
  'open-file.png', 'openbrwsr.gif', 'openMapFile.gif', 'openSection.gif', 'openseparate_co.png',
  'open_history.png', 'open_incl.gif', 'open_include.gif', 'open_log.png', 'open_new.gif',
  'open_replace.png', 'orgate16.png', 'orgate24.png', 'osresources_view.gif',
  'otherprojects_workingsets.png', 'outline_mark.png', 'output16.png', 'output24.png',
  'outputSection.png', 'outputSnapshot.png', 'outputSnapshot2x.png', 'output_folder_obj.gif',
  'output_obj.gif', 'override.png', 'override_icon.gif', 'overview_32.png', 'overview_48.png',
  'package_obj_grey.png', 'pack_folder.png', 'pack_group_blue.png', 'pack_group_green.png',
  'page_delete.png', 'page_gear.png', 'palette_view.png', 'passthrough16.png',
  'passthrough24.png', 'pcb_project_16x16.png', 'pdf.gif', 'pdficon_small.png',
  'pencil_secure.png', 'perf_analysis.gif', 'peripheral.png', 'person-me.gif',
  'plain_file_obj.png', 'player_pause.png', 'player_play.png', 'player_repeat.png',
  'player_stop.png', 'plugin.png', 'plugin_add.png', 'plugin_delete.png', 'plugin_disabled.png',
  'plugin_edit.png', 'plugin_error.png', 'plugin_go.png', 'plugin_link.png', 'plus_16_16.gif',
  'popup_menu.png', 'prefix.gif', 'prefs.gif', 'prev_trace_record_nav.gif', 'print_topic.png',
  'prj_file_obj.gif', 'problemDetails.gif', 'profileEclipse.gif', 'profileTarglet.gif',
  'profileTargletDamaged.gif', 'profileUnknown.gif', 'profileUnknownDamaged.gif',
  'profile_obj.png', 'program_rel_path_obj.gif', 'proinst_obj.gif', 'Project.gif',
  'projectTemplate.png', 'project_icn.gif', 'proj_anchor_obj.gif', 'prompt.gif', 'property.png',
  'prop_edt.gif', 'pull.png', 'pull_with_options.png', 'push.png', 'QEConfiguratorComponent.png',
  'qe_navi.png', 'quickstartguides.png', 'rasettings.png', 'rbrkpd_ovr.gif', 'rbrkp_ovr.gif',
  're-rt.gif', 'readwrite.gif', 'RealTimeRefreshIntervalOptionButton.gif',
  'RealTimeRefreshIntervalOptionButtonOld.gif', 'rebase_interactive.gif', 'recursiv.bmp',
  'rec_referencedby_co.gif', 'rec_relatesto_co.gif', 'red.gif', 'reduce_font.png', 'red_bug.gif',
  'red_bug_assist.gif', 'red_cross.gif', 'refactorings_obj.png', 'refactoring_obj.png',
  'reference.png', 'referencedby_co.gif', 'reflog.gif', 'refreshall.gif', 'refreshalways.gif',
  'RefreshCache.gif', 'refreshmanual.gif', 'refreshonbreak.gif', 'refresh_auto.gif',
  'refresh_co.gif', 'regex.png', 'registerd_obj.gif', 'registergroupd_obj.gif',
  'registergroup_obj.gif', 'register_bit.png', 'register_obj.gif', 'relatestoMultiple_co.gif',
  'relatesto_co.gif', 'relation_obj.gif', 'reltopics_co.png', 'remote_entry_tbl.png',
  'remove_all.gif', 'remove_all_read.gif', 'remove_component.png', 'remove_files.gif',
  'replace.png', 'replace_all.png', 'repository-middle.png', 'repository.gif',
  'repository_rep.png', 'repo_rep.gif', 'reset.gif', 'resource.png', 'restart_all.png',
  'restart_cheatsheet.png', 'restart_task.png', 'restore_default.png', 'restore_log.png',
  'restore_welcome.png', 'resume_at_line.gif', 'resume_at_line_co.gif', 'return_to_start.png',
  'reverseresume.gif', 'reversestepinto.gif', 'reversestepover.gif', 'reversetoggle.gif',
  'reverse_resume.gif', 'reverse_stepinto.gif', 'reverse_stepover.gif', 'reverse_toggle.gif',
  'reverse_toggle_hw_off.png', 'reverse_toggle_hw_on.png', 'reverse_toggle_sw_off.png',
  'reverse_toggle_sw_on.png', 'revert.png', 'review_ccs_task.png', 'reword.png', 'rewrite.gif',
  'rewrite_entry.gif', 're_allocate.png', 're_allocate_disable.png', 'RSDocs.png',
  'RSSupport.png', 'RTmemorybrowser_view.gif', 'RTOSComponent.png', 'RTOSComponentWithInfo.png',
  'RTOSConfiguratorComponent.png', 'RTOShandler.bmp', 'RTOStask.bmp', 'rt_disabled.png',
  'rt_disable_all_updates.png', 'RT_enable.gif', 'rt_enabled.png', 'rt_refresh.gif',
  'rt_start_recording.png', 'rt_stop_recording.png', 'ruler.png', 'runBwd.gif', 'runFwd.gif',
  'run_sbook.gif', 'run_script.png', 'savetrace.gif', 'save_console.gif', 'save_file.png',
  'scfg.gif', 'scopeset_obj.png', 'script.png', 'scripted_view.png', 'script_exception.png',
  'script_explorer.png', 'script_keywords.png', 'script_shell.png', 'script_ui_integration.png',
  'search-commit.png', 'searchhit_obj.png', 'searchpage.gif', 'search_all.png', 'search_bug.gif',
  'search_in_area.png', 'search_repository.png', 'search_requirement.png', 'section.png',
  'secure.png', 'secure_storage.gif', 'selectall.gif', 'selectMap.gif', 'selector16.png',
  'selector24.png', 'select_device.png', 'select_next.png', 'select_prev.png', 'select_view.png',
  'SetExpression.gif', 'SetExpressionValue.gif', 'sethitcount_co.gif', 'setRange.gif',
  'settings_disabled.gif', 'sha1.png', 'shad_co.gif', 'shlib_obj.gif', 'showasarray_co.gif',
  'showcat_co.png', 'showdesc_co.png', 'showMonitorPoints.png', 'showpaths_obj.gif',
  'show_all.png', 'show_ascii.gif', 'show_categories.png', 'show_parents.gif', 'show_paths.gif',
  'show_versions.png', 'sign-commit.png', 'signal0_co.gif', 'signals_view.gif', 'signal_co.gif',
  'signal_obj.gif', 'signed-off.png', 'single_chip.gif', 'skip_ccs_task.png', 'skip_status.png',
  'skip_task.png', 'small_bug.gif', 'SMSCLDisassembly.png', 'snippet.png', 'software.png',
  'software_16x16.png', 'solution_16x16.png', 'solution_32x32.png', 'solution_nav.png',
  'sourceEditor.gif', 'source_tab.gif', 'spellcheck.gif', 'squash-down.png', 'squash-up.png',
  'src.gif', 'src_file_icn.gif', 'src_icn.gif', 'sroot2_obj.gif', 'ssh.png', 'staging.png',
  'start.png', 'starttracing.gif', 'startup_tab.gif', 'start_ccs_task.png',
  'start_cheatsheet.png', 'start_measurement.png', 'start_measurement_without_rebuild.png',
  'start_script_recording.png', 'start_task.png', 'start_timer.gif', 'start_timer16x16.gif',
  'start_timer16x16_1.png', 'start_timer16x16_2.png', 'start_timer16x16_3.png',
  'start_timer16x16_4.png', 'start_timer_Disabled.gif', 'start_timer_Disabled16x16.gif',
  'start_tracing_obj.gif', 'stash-apply.png', 'stash-create.png', 'stash.png',
  'state_sort_co.png', 'status.png', 'stckframe_user.png', 'stepBwd.gif', 'stepFwd.gif',
  'steps.gif', 'stop2_24.png', 'stop2_hot_24.png', 'stopall_co.gif', 'stoptracing.gif',
  'stop_script_recording.png', 'stop_timer.gif', 'stop_timer16x16.gif', 'stop_timer16x16_1.png',
  'stop_timer16x16_2.png', 'stop_timer16x16_3.png', 'stop_timer16x16_4.png',
  'stop_timer_Disabled.gif', 'stop_timer_Disabled16x16.gif', 'stop_tracing_obj.gif',
  'stop_visual_trace.gif', 'StringToStringMapEntry.gif', 'struct.png', 'structfo_obj.gif',
  'subentry_obj.png', 'submodules.png', 'substitute_obj.png', 'suffix_entry.gif', 'sufix.gif',
  'supported.gif', 'swtchart.png', 'SymbolCross_red.png', 'SymbolTick_green1.png',
  'SymbolTick_green2.png', 'Synchronize.gif', 'synchronize.png', 'synchronize_source_view.png',
  'synch_toc_nav.png', 'systeminclude_co.gif', 'systemlocallive_obj.gif', 'systemlocal_obj.gif',
  'system_design_16x16.png', 'system_peripheral.png', 's_file_obj.gif', 's_obj.gif',
  'tag_generic_deemphasized_obj.gif', 'tag_generic_emphasized_obj.gif', 'target_build.png',
  'target_edit.gif', 'target_filter.gif', 'target_obj.gif', 'task_choice.png',
  'task_sequence.png', 'task_set.png', 'tc_icon.png', 'tc_preferred.gif', 'template_co.gif',
  'terminateall.png', 'textfile_obj.gif', 'text_edit.gif', 'text_obj.gif', 'threadgroup_obj.gif',
  'threads_obj_b.gif', 'threads_obj_g.gif', 'threads_obj_r.gif', 'thread_and_monitor_obj.gif',
  'thread_icon.gif', 'thread_obj_b.gif', 'thread_obj_g.gif', 'thread_obj_r.gif', 'tick_small.png',
  'timelength.png', 'timer.gif', 'time_obj.png', 'toc_closed.png', 'toc_open.png',
  'toolbar_pinned.gif', 'toolbar_pinned_b.gif', 'toolbar_pinned_g.gif',
  'toolbar_pinned_multi.gif', 'toolbar_pinned_r.gif', 'topic.png', 'topic_small.png',
  'tracecontrol_view.gif', 'tracevariables.gif', 'trace_folder_ovr.png', 'trace_nature_ovr.gif',
  'track.png', 'trash_flat.png', 'trcpd_obj.gif', 'trcp_obj.gif', 'tree.gif', 'trep_obj.gif',
  'trigger.png', 'txtext.gif', 'typedeffo_obj.gif', 'type_hierarchy.gif', 'type_parameter.png',
  't_file.gif', 't_itron.bmp', 't_itronm.bmp', 't_modulm.bmp', 't_omitte.bmp', 't_omittm.bmp',
  't_recurm.bmp', 't_recurs.bmp', 't_RTOShandler.bmp', 't_RTOShandler_m.bmp', 't_RTOStask.bmp',
  't_RTOStask_m.bmp', 't_unaddm.bmp', 't_unaddr.bmp', 't_unrefe.bmp', 't_unrefm.bmp',
  't_variadic.bmp', 't_var_m.bmp', 'unaddress.bmp', 'uncall.gif', 'uncheckAll.gif',
  'unchecked.png', 'unchecked_disabled.png', 'uncheckradio.png', 'uncheck_all.png', 'uncover.gif',
  'unionfo_obj.gif', 'unit.png', 'unknown_type_obj.gif', 'unlink.png', 'unlock.gif',
  'unreference_obj.gif', 'unstage.png', 'unstage_all.png', 'unsupported.gif', 'untrack.png',
  'untracked_file.png', 'update_old.gif', 'update_problems.png', 'user.png', 'using_obj.gif',
  'value.png', 'value_delete.gif', 'value_new.gif', 'value_show.gif', 'vard_aggr.gif',
  'vard_pointer.gif', 'vard_simple.gif', 'variable.png', 'variable_local_obj.gif',
  'variable_obj.gif', 'variadic.bmp', 'var_aggr.gif', 'var_auto.png', 'var_env.gif',
  'var_global.gif', 'var_global_aggr.gif', 'var_pointer.gif', 'var_simple.gif',
  'var_simple_aggr.gif', 'var_static.gif', 'var_static_aggr.gif', 'var_string.gif',
  'vectorCatch.png', 'version.gif', 'version_rep.png', 'video.png', 'videos.png', 'view.png',
  'viewMenu.png', 'Views.png', 'void_type.png', 'warn.png', 'warnDefaultBoard.png',
  'warnImage.png', 'Warning.png', 'watch.png', 'watchpoint_co.gif', 'watch_globals.gif',
  'webresources.png', 'web_app.png', 'whole_word.png', 'WorkingSet.gif', 'WorkingSetGroup.gif',
  'WorkingSetsModelFile.gif', 'workspace.gif', 'workspace_16x16.png', 'workspace_32x32.png',
  'workspace_connected_24x19.png', 'workspace_not_connected_24x19.png',
  'workspace_not_connected_dark_24x19.png', 'wrap_lines.png', 'wsp_includefolder.gif',
  'xmlcatalog_obj.gif', 'XMLFile.gif', 'XSDFile.gif', 'yellow.gif', 'yellow_bug.gif',
  'yellow_bug_assist.gif', 'zip.png',
];

/// A file whose icon key has a drawing shows that drawing: the toolbar's label printing and the
/// search field's clear button load their images by file, other parts by `icon://` key.
const _filesOfKeys = {
  'patientenetikette.png': 'patientetikette',
  'auftragsetikette.ico': 'versionedetikette',
  'cross_small.png': 'clear',
  'documents_stack.png': 'document_stack',
  'bbs_perspective.png': 'perspective_bbs',
  'kontakt_perspective.png': 'perspective_contacts',
  'leistung_perspective.png': 'perspective_leistungen',
};

/// Image names an Eclipse-based development tool uses: its plugins' toolbar, view, perspective and
/// wizard icons, the object and decoration icons its trees show, and those read live from its main
/// window and common dialogs. Each shows a pack icon. Its brand logos are left out: they keep their
/// bitmap.
const _ideToolIcons = [
  'abap_application', 'abap_doc_export', 'abap_help', 'abap_log', 'abap_messaging_channel',
  'abap_ovr', 'abap_perspective', 'abap_push_channel', 'abap_repository_obj',
  'abap_repository_obj_2', 'abap_repository_obj_3', 'abap_repository_object_generator',
  'abap_search', 'AbapBreakpoint', 'AbapDocument', 'AbapTestCockpit', 'abort_ovr', 'ACCORDION',
  'aci', 'act_graph', 'action', 'action_parameter', 'actionX', 'activate', 'activate_multi',
  'alphab_sort_co', 'alternativeKey', 'alternativeKeyX', 'annot_propagation_view', 'Annotation',
  'Annotation_decorator', 'api_cloud', 'application_config', 'application_log_object', 'area',
  'ars_api_catalog', 'ars_api_state', 'association', 'AssociationDeclaration', 'associationX',
  'atc_check', 'atc_check_category', 'atc_check_message', 'atc_check_parameter',
  'atc_check_variant', 'atc_exemptions', 'AtcProblemsView', 'AtcResultBrowser', 'aunit_view',
  'authorization_context_bdef', 'authorizationObject', 'authorizationObjectX', 'backward_nav',
  'badi', 'behavior_characteristic', 'behavior_definition_action',
  'behavior_definition_determination', 'behavior_definition_entity', 'behavior_definition_event',
  'behavior_definition_function', 'behavior_definition_obj',
  'behavior_definition_standard_operation', 'behavior_definition_validation',
  'BIAPPLICATION_FRAME', 'bkmrk_nav', 'block_selection_mode', 'bo', 'bo_extension',
  'bopf_breadcrumbToggle', 'BREAD_CRUMB', 'BreadCrumbStep', 'brkp_obj', 'BrowseType', 'build_exec',
  'BUSINESS_GRAPHICS', 'Button', 'BUTTON_CHOICE', 'BUTTON_ROW', 'C_TABLE', 'C_TABLE_COLUMN',
  'C_TABLE_STANDARD_CELL', 'calendar_clock', 'call_hierarchy', 'Caption', 'CATEGORY',
  'category-new', 'cds_internal_usage', 'cds_vnt', 'change_document', 'Change_Owner',
  'cheatsheet_view', 'check', 'check_package', 'CHECKBOX_GROUP', 'CheckinStatusInSync', 'chilly',
  'chilly_0', 'chilly_0_fixed', 'chilly_1', 'chilly_1_fixed', 'chilly_2', 'chilly_2_fixed',
  'chilly_3', 'chilly_3_fixed', 'cinc_obj', 'class_hi', 'class_obj', 'class_ovr', 'class_pool_obj',
  'clear_co', 'cloneGit', 'code_composer', 'code_predict', 'collapseall', 'CollectFiles', 'Column',
  'columntable', 'comm_log', 'compare_method', 'compare_view', 'component', 'component_config',
  'ComponentController', 'componentInterface', 'componentInterfaceDefinition', 'componentsFolder',
  'composite_ui_building_block', 'conditionDec', 'configration_object', 'console_view',
  'consumerFactory', 'consumerMapping', 'context', 'contract', 'contractImplementation',
  'copy_edit', 'copy_edit_co', 'correction_move', 'coverage', 'coverage08', 'coverage09',
  'coverage10', 'coverage11', 'coverage12', 'cpri_obj', 'cpro_obj', 'cpub_obj', 'cpyqual_menu',
  'create_transport_task', 'createdInABAP', 'createdInWebIDE', 'customController', 'cut_edit',
  'data_element_obj', 'database_table', 'database_table_index', 'datapreview_boolean',
  'datapreview_date', 'datapreview_datetime', 'datapreview_numeric', 'datapreview_string',
  'datapreview_time', 'DataType', 'datatype', 'DATE_NAV_LEGEND', 'DATE_NAV_MARKING',
  'DATE_NAVIGATOR', 'db_procedure_proxy_obj', 'dbrkp_obj', 'dcl_obj', 'DDIC_BIND_IMAGE', 'ddl_obj',
  'ddla_obj', 'ddlx_obj', 'debug_abap_application', 'debug_exc', 'debuglast_co',
  'definingtype_sort_co', 'delete_edit', 'delete_obj', 'deleteDecorator', 'deletedInABAP',
  'deletedInWebIDE', 'delivery_unit_proxy', 'dependency_rule', 'determination', 'determinationX',
  'diamond', 'diamond_amber', 'diamond_green', 'diamond_red', 'displayData', 'domain',
  'DRAG_SOURCE_INFO', 'dras_obj', 'DROPDOWN_BY_IDX', 'DROPDOWN_BY_KEY', 'drty_obj', 'dsfd_obj',
  'dsfi_obj', 'dtdc_obj', 'dteb_obj', 'dtsc_obj', 'editconfig', 'elementX', 'enhancement_obj',
  'enhancement_spot', 'enhancement_stmnt_obj', 'entity', 'error_log', 'esr_icon', 'event_binding',
  'event_consumption_model', 'event_object', 'eventpac_obj', 'eventpri_obj', 'eventpro_obj',
  'eventpub_obj', 'exc_location', 'exc_object', 'except_op', 'exception_obj',
  'exemptionApprovedDec', 'exemptionRejectedDec', 'expandall', 'EXPLANATION', 'export_wiz',
  'Expression', 'external_tools', 'facet_abap_language_version', 'facet_application_component',
  'facet_changed_by_user', 'facet_changed_date', 'facet_creation_date', 'facet_favorites',
  'facet_group_type', 'facet_language', 'facet_modification_state', 'facet_object_type',
  'facet_original_system', 'facet_software_component', 'facet_user', 'fastview_restore',
  'favorite_packages', 'favorite_users', 'favorites', 'feature_explorer_view', 'feature_toggle',
  'feed_view', 'field_default_obj', 'field_private_obj', 'field_protected_obj', 'field_public_obj',
  'fields_co', 'fieldsymbol_obj', 'FILE_DOWNLOAD', 'FILE_UPLOAD', 'filter_history', 'filter_ps',
  'finclude', 'fiori_ui_app', 'fiori_ui_page', 'fiori_ui_space', 'FLASH_ISLAND', 'fldr_obj',
  'floorplan', 'floorplan_configurations', 'focus', 'focus-disabled', 'folder', 'fontSizeDecrease',
  'fontSizeIncrease', 'form', 'FORMATTED_TEXT_EDIT', 'FORMATTED_TEXT_VIEW', 'forward_nav',
  'friend_obj', 'fugr_obj', 'fugr_ovr', 'func_obj', 'Function', 'GAF', 'GANTT', 'generate_proxy',
  'generic_element', 'GEO_MAP', 'globalvariable', 'go_to_exc', 'gotoobj_tsk', 'GRID_DATA',
  'GRID_LAYOUT', 'GROUP', 'GroupBy', 'Having', 'hdi_namespace', 'hdiNamespace', 'heart', 'help',
  'help_contents', 'help_search', 'history_list', 'history_working_set_obj', 'HORIZONTAL_GUTTER',
  'iam_app', 'iam_authorization_defaults', 'iam_authorization_field', 'iam_authorization_object',
  'iam_business_catalog', 'iam_business_catalog_app_assignment',
  'iam_business_catalog_role_template_assignment', 'iam_business_role_template',
  'iam_communication_scenario', 'iam_inbound_service', 'iam_outbound_service', 'iam_package',
  'iam_package_assignment', 'iam_restriction_field', 'iam_restriction_type', 'iconCheckVariants',
  'Image', 'import_wiz', 'importdir_wiz', 'inactive_dec', 'inactive_source', 'inboundPlug',
  'include', 'INPUT_FIELD', 'int_obj', 'integration_forecast', 'INTERACTIVE_FORM',
  'InterfaceViewController', 'intersect_op', 'INVISIBLE_ELEMENT', 'ITEM_LIST_BOX', 'iu_obj',
  'iu_update_obj', 'JoinedDataSource', 'jperspective', 'json_array', 'json_boolean', 'json_null',
  'json_number', 'json_object', 'json_string', 'jumpToLine', 'key', 'knowledge_transfer_doc_obj',
  'last_edit_pos', 'layout_co', 'ldb_schema', 'Leading_entity', 'LEGEND', 'lightbulb',
  'LINK_CHOICE', 'LINK_TO_ACTION', 'LINK_TO_URL', 'List', 'local_clif_decorator', 'lock_object',
  'Log', 'logpoint_active', 'logpoint_active_grayed', 'logpoint_inactive',
  'logpoint_inactive_grayed', 'logpoints', 'mark_occurrences', 'marketplace16', 'meDeleteMessage',
  'MENU', 'MENU_ACTION_ITEM', 'MENU_BAR', 'MENU_CHECKBOX', 'MENU_RADIOBUTTON', 'MENU_SEPARATOR',
  'MESSAGE_AREA', 'messageclass', 'messageType', 'methpri_obj', 'methpro_obj', 'methpub_obj',
  'MIME_BIND_IMAGE', 'MLT_ACCORDION_ITEM', 'MLT_BREAD_CRUMB_STEP', 'modifiedInABAP',
  'modifiedInWebIDE', 'module', 'MULTIPLE_PHASE', 'nav_stop', 'NETWORK', 'new_abap_push_channel',
  'new_abap_repository_obj', 'new_abap_repository_obj_2', 'new_abap_repository_obj_3',
  'new_application_log_object', 'new_ars_api_catalog', 'new_behavior_definition',
  'new_change_document', 'new_data_element', 'new_database_table', 'new_database_table_index',
  'new_db_procedure_proxy_wiz', 'new_dec', 'new_delivery_unit_proxy_wiz', 'new_dependency_rule',
  'new_domain', 'new_enhbo_wiz', 'new_event_binding', 'new_event_consumption_model',
  'new_event_object', 'new_feature_toggle', 'new_iam_app_wiz', 'new_iam_authorization_defaults',
  'new_iam_authorization_field', 'new_iam_authorization_object',
  'new_iam_business_catalog_app_assignment_wiz',
  'new_iam_business_catalog_role_template_assignment', 'new_iam_business_catalog_wiz',
  'new_iam_business_role_template', 'new_iam_communication_scenario', 'new_iam_outbound_service',
  'new_iam_package', 'new_iam_package_assignment', 'new_iam_restriction_field',
  'new_iam_restriction_type', 'new_knowledge_transfer_doc', 'new_lock_object', 'new_messageclass',
  'new_number_range_object', 'new_package', 'new_persp', 'new_predefined_field', 'new_repo_object',
  'new_service_consumption_model_wiz', 'new_set_get_parameter', 'new_smbc',
  'new_soap_provider_model', 'new_source', 'new_structure', 'new_table_type', 'new_test_class',
  'new_transformation', 'New_Transport_Request', 'new_viewDefinition_wiz', 'new_virtual_folder',
  'new_wiz', 'newatc_check_category_wiz', 'newatc_check_variant_wiz', 'newatc_check_wiz',
  'newbo_wiz', 'newclass_wiz', 'newdcl_obj', 'newddl_wiz', 'newddla_wiz', 'newddlx_wiz',
  'newdras_wiz', 'newdrty_wiz', 'newdsfd_wiz', 'newdsfi_wiz', 'newdtdc_wiz', 'newdteb_wiz',
  'newdtsc_wiz', 'newenhancement_spot_wiz', 'newenhancement_wiz', 'newfinc_wiz', 'newfiori_ui_app',
  'newfiori_ui_page', 'newfiori_ui_space', 'newfugr_wiz', 'newfunc_wiz', 'newinc_wiz',
  'newint_wiz', 'newldb_schema', 'newpackage_interface', 'newprj_wiz', 'newprog_wiz',
  'NewServiceConsumer', 'newsrvb_wiz', 'newsrvd_wiz', 'next_edit_pos', 'next_nav', 'node',
  'nodesvariable_obj', 'notes', 'notification', 'number_range_object', 'obj_chilly_0_fixed',
  'object_favorites_add', 'object_favorites_remove', 'object_relations_view',
  'objectSetPlayground', 'OFFICE_CONTROL', 'ok_ovr', 'old_feature_toggle',
  'old_feature_toggle_obj', 'OneView_Datasource', 'open-task', 'open_in_project',
  'Open_Request_Task', 'open_type', 'operation', 'other_context', 'other_object',
  'other_transport_request', 'OTR_BIND_IMAGE', 'outboundPlug', 'outline_co', 'OVP', 'package_dec',
  'package_interface_obj', 'package_obj', 'package_obj_user', 'package_tilted_obj', 'PAGE_HEADER',
  'parameter_changing_obj', 'parameter_exporting_obj', 'parameter_importing_obj',
  'parameter_returning_obj', 'parameter_table_obj', 'partly_active_dec', 'partly_active_source',
  'paste_edit', 'PAT_CONTENT_AREA', 'PAT_SEQUENCE', 'PAT_TAB', 'PAT_TABSTRIP', 'PAT_TRAY',
  'pbLink', 'PHASE', 'PHASE_INDICATOR', 'pi', 'pin', 'pin_editor', 'POINT', 'POPIN', 'popup_menu',
  'popup_menu_disabled', 'predefined_field', 'prev_nav', 'preview_ovr', 'print_edit',
  'private_dec', 'problem', 'problems_view', 'profile_exc', 'profile_obj', 'profiling', 'prog_obj',
  'prog_ovr', 'PROGRESS_INDICATOR', 'progress_none', 'prop_ps', 'proposename', 'protected_dec',
  'public_dec', 'query', 'query-new', 'queryX', 'RADIOBUTTON', 'RADIOBUTTON_GROUP_BY_IDX',
  'RADIOBUTTON_GROUP_BY_KEY', 'readonly_dec', 'readwrite_obj', 'Reassign_Task',
  'receiving_package_event', 'receiving_private_event', 'receiving_protected_event',
  'receiving_public_event', 'redefinition_dec', 'redo_edit', 'refresh', 'refresh_nav',
  'relation_explorer', 'rem_all_co', 'remove_favorite', 'remove_package', 'remove_user',
  'repo_rep', 'resource_persp', 'RFC_consumerProxy', 'RFC_Destination', 'RFC_Name', 'ROAD_MAP',
  'ROAD_MAP_STEP', 'ROW_REPEATER', 'run_exc', 'runclass', 'runlast_co', 'runtime_error',
  'runtoline_co', 'sapgui', 'sapgui_obj', 'sapguiwait', 'saplogonproject_ovr', 'save_edit',
  'saveall_edit', 'saveas_edit', 'scalar_string', 'scenariodefinition', 'scp', 'SCROLL_CONTAINER',
  'search', 'search_help', 'search_src', 'searchm_obj', 'searchres', 'secondary_key',
  'SecondaryObjects', 'segment_edit', 'select_options', 'selected_transport_request',
  'SelectListEntry', 'semanticContract', 'SERIES', 'service_consumption_model_obj',
  'service_registry', 'serviceProvider', 'set_get_parameter_obj', 'SetupModelFile',
  'show_whitespace_chars', 'showbound', 'showmandatory', 'skip_brkp', 'smartmode_co', 'smbc',
  'soamanager', 'soap_provider_model', 'Sort_And_Compress', 'SPLITTER', 'sql_trace', 'Sqlmview',
  'srvb_obj', 'srvd_obj', 'standard_association_operation', 'star', 'stop', 'structure_obj',
  'subroutine', 'synced', 'TAB', 'Table', 'TABLE_COLUMN', 'TABLE_COLUMN_GROUP',
  'TABLE_ROW_GROUPING', 'TABLE_SCRL_TIP_PRVDR', 'TABLE_SEL_MENU_CFG', 'TABLE_SNGL_MARK_CELL',
  'TABLE_STANDARD_CELL', 'TABLE_SUM_HIER_CELL', 'TABLE_SUMMARY_CELL', 'table_type_obj',
  'tablesvariable_obj', 'TABSTRIP', 'task-active-centered', 'task-bug-new',
  'task-inactive-centered', 'task-new', 'task_obj', 'technical_settings', 'template_obj',
  'templates', 'test_co', 'test_filter_abort', 'test_filter_err_fail', 'test_filter_not_executed',
  'test_filter_ok', 'test_filter_warning', 'test_run_obj', 'test_seam', 'testexplorer',
  'testfail_tolerable', 'testpreview', 'testshell', 'TEXT_BAR', 'TEXT_EDIT', 'TEXT_VIEW',
  'textsymbol', 'TIME_VALUE', 'TIMED_TRIGGER', 'toc_link_obj', 'toggle_active_inactive',
  'toggle_breadcrumb', 'TOGGLE_BUTTON', 'TOGGLE_LINK', 'TOOLBAR', 'TOOLBAR_BTN_CHOICE',
  'TOOLBAR_BUTTON', 'TOOLBAR_DROPDOWN_BY_IDX', 'TOOLBAR_DROPDOWN_BY_KEY', 'TOOLBAR_INPUT_FIELD',
  'TOOLBAR_LINK_CHOICE', 'TOOLBAR_LINK_TO_ACTION', 'TOOLBAR_LINK_TO_URL', 'TOOLBAR_SEPARATOR',
  'TOOLBAR_TOGGLE_BTN', 'trace_editor', 'trace_request_view', 'traces_view', 'transformation',
  'translation_hub', 'transport', 'transport_request', 'transport_request_assignment',
  'transport_task', 'transportReleased_ovr', 'TRAY', 'TREE', 'tree_1', 'TREE_BY_NST_TABLE_COL',
  'TREE_ITEM_TYPE', 'TREE_NODE_TYPE', 'TRI_STATE_CHECKBOX', 'tricks', 'trigger', 'tsearch_obj',
  'tsuite_ignored', 'tsuite_run_obj', 'tsuitefail_tolerable', 'tsuitepreview', 'tt_element',
  'typegroup', 'typegroup_new', 'undo_edit', 'union_op', 'unlock', 'unresolvableCondition',
  'update_dependencies', 'update_gear', 'url', 'validation', 'validationX', 'view',
  'VIEW_CONTAINER_UIELEMENT', 'view_menu', 'viewDefinition', 'views', 'virtual_folder',
  'virtual_folder_api_state', 'virtual_folder_application_component',
  'virtual_folder_creation_date', 'virtual_folder_favorites', 'virtual_folder_group_type',
  'virtual_folder_language', 'virtual_folder_modification_state', 'virtual_folder_object_type',
  'virtual_folder_original_system', 'virtual_folder_package', 'virtual_folder_user',
  'waiting_13x13', 'waiting_16x16', 'watchpoint', 'wda_application', 'wda_view', 'WEB_WIDGET',
  'welcome16', 'Where', 'where_used', 'window', 'windows', 'wordwrap', 'worklistRootNode',
  'xsl_element',
];

/// A hardware design and verification IDE's image files (its views, editors, outline and hierarchy
/// trees, waveform, lint and debug toolbars, wizard banners): each shows a pack icon in the set's
/// style. Brand logos and overlays are left out.
const _hdlIdeIconFiles = [
  'accessmodification_watchpoint', 'access_watchpoint', 'address_sort', 'add_correction',
  'add_to_buildpath', 'ai-assistant', 'ai-blueprints-library', 'ai-new-chat', 'ai-save-blueprint',
  'ai-show-history', 'ai-show-last-chat', 'alignbottom', 'alignleft', 'all_co', 'all_instances',
  'alphab_sort', 'always_obj', 'any_design_instance_obj', 'any_design_instance_warn_obj',
  'any_design_parent_obj', 'appinfo_category', 'architecture_gray_obj', 'architecture_obj',
  'argument_obj', 'arraypartition_obj', 'assert_concurrent', 'assert_immediate_deferred',
  'assert_obj', 'assignment_pattern', 'assign_obj', 'assume_immediate_deferred', 'assume_obj',
  'attribute_obj', 'author', 'autoform_menu', 'begin-end_block', 'blackbox_obj',
  'blackbox_obj_gray', 'block_obj', 'breadcrumb_select', 'breadcrumb_toggle', 'buffer_port',
  'buildfile', 'buildfile_black_transparent', 'buildfile_gray', 'buildfile_linked',
  'build_config_tree_alt', 'callhierarchy', 'case', 'case_item', 'category_sort', 'chaining',
  'checker_instance_obj', 'checker_obj', 'checks_view', 'check_obj', 'CHV_function_override',
  'CHV_override_task', 'CHV_possible_function', 'CHV_static_function', 'CHV_static_task',
  'ch_callees', 'ch_callers', 'class_gray_obj', 'class_hierarchy_collect', 'class_instance_obj',
  'class_obj', 'clear_lint_on_file', 'clear_quick_search', 'clocking_obj', 'closed_folder',
  'collapse_tree', 'color_mode_dark', 'color_mode_light', 'comment', 'compile_order',
  'component_gray_obj', 'component_instance_obj', 'component_obj', 'conditional',
  'configuration_gray_obj', 'configuration_instance_obj', 'configuration_obj',
  'configure_output_folder', 'config_db_get', 'config_db_set', 'config_db_view', 'connection_tab',
  'connect_ports', 'constant_obj', 'constraint_obj', 'constructor_obj', 'copy', 'copy_full_path',
  'correction_rename', 'count_edges', 'coverage', 'coverage_bin', 'coverage_cross_obj',
  'coverage_item_obj', 'coverage_obj', 'coverage_transition_obj', 'cover_concurrent',
  'cover_immediate', 'cover_immediate_deferred', 'cpp_perspective', 'create_new_folder',
  'c_file_obj', 'c_root_obj', 'debugt_obj', 'decrease_font_size', 'delete_config',
  'delete_template', 'design_beta', 'design_hierarchy', 'design_hierarchy_top', 'diagrams',
  'disabled_sts', 'drop_to_frame', 'dummy_module_instance_obj', 'duplicate_config',
  'ecom_file_obj', 'editor_emulation', 'edit_template', 'else', 'emacs-auto', 'emacs-delete',
  'emacs-indent', 'emacs-inject', 'entity_gray_obj', 'entity_instance_obj', 'entity_obj',
  'enum_item_obj', 'envvar_obj', 'error_alt_obj', 'error_sts', 'error_tsk', 'event_obj',
  'exec_sort', 'expand_tree', 'expansion_marker', 'expect_obj', 'export_as_wavedrom_dark_theme',
  'export_as_wavedrom_light_theme', 'export_config', 'extend_co', 'e_debug', 'e_file_gray_obj',
  'e_file_linked_obj', 'e_file_obj', 'e_file_obj_black_transparent', 'e_perspective', 'e_search',
  'factory_overrides_view', 'factory_over_co', 'field_default_obj', 'field_obj',
  'field_registered', 'filenav_nav', 'file_obj', 'file_with_error', 'filter',
  'filter_folder_funnel', 'filter_private', 'filter_project_funnel', 'filter_resource_funnel',
  'folder', 'folder_clean', 'folder_fill', 'fork_join_obj', 'fork_join_process_obj',
  'format_specifier', 'function_obj', 'generate_gray_obj', 'generate_obj', 'generic',
  'generic_obj', 'graphviz_help', 'graphviz_preferences', 'graphviz_select',
  'graphviz_zoom_fit_canvas', 'graphviz_zoom_in', 'graphviz_zoom_original', 'graphviz_zoom_out',
  'gui_filters', 'gui_filters_mini', 'gui_filters_mini_disabled', 'half_predefined_sln_action_obj',
  'half_predefined_sln_component_obj', 'half_predefined_sln_token_obj',
  'half_predefined_struct_obj', 'half_predefined_unit_obj', 'hide_generates', 'hierarchicalLayout',
  'hierarchy', 'hierarchy_co', 'history', 'history_list', 'hit_sts', 'ignore_file', 'implm_co',
  'import_config', 'increase_font_size', 'indent_guide', 'information', 'info_sts', 'inher_co',
  'initial_block', 'inout_port', 'insert_template', 'inspect', 'inspect_layout', 'instances',
  'instance_gray_obj_alt_alt', 'instance_loop_obj', 'instance_obj_alt_alt',
  'instance_tree_collect', 'interface_class_gray_obj', 'interface_class_obj', 'interface_gray_obj',
  'interface_instance_gray_obj', 'interface_instance_obj', 'interface_obj', 'interface_port',
  'internal_browser', 'in_port', 'isolation_strategies', 'isolation_strategy', 'jump_to_time',
  'jump_to_time_logviewer', 'keyboard_shortcuts', 'keyword_obj', 'large_file', 'launch_main_tab',
  'layers', 'lazy_resources_dark', 'lazy_resources_light', 'library_obj', 'line_match',
  'linkage_port', 'linked_rename', 'linter', 'linting_error', 'linting_info',
  'linting_waivers_floating', 'linting_warning', 'lint_act', 'list_obj', 'ln_br', 'ln_fail_br',
  'local_param_obj', 'logviewer', 'logviewer_gray', 'logviewer_pin', 'loop_block', 'macros',
  'macro_trace', 'main_tab', 'mark_as_failed', 'mark_as_passed', 'mark_as_unknown',
  'mark_occurrences', 'method_layers_collect', 'method_obj', 'method_type',
  'modification_watchpoint', 'module_gray_obj', 'module_instance_gray_obj', 'module_instance_obj',
  'module_obj', 'module_select', 'mod_port', 'more', 'multi_dir_port', 'never_translate', 'new',
  'newfile_wiz', 'newfolder_wiz', 'new_br', 'new_config', 'new_linked_res_wiz', 'new_template',
  'new_untitled_text_file', 'new_xml', 'no_dir_port', 'on_event_obj', 'open_resource', 'outline_co',
  'out_port', 'over_co', 'ovm', 'ovm2uvm', 'ovm_autofix', 'ovm_automatic_sts',
  'ovm_check_properties', 'ovm_compliance', 'ovm_component_obj', 'ovm_field_corrupted',
  'ovm_field_warning', 'ovm_lint_shortcut', 'ovm_manual_sts', 'ovm_report_architecture_tab',
  'ovm_report_checks_tab', 'ovm_report_refresh', 'ovm_report_refresh_failed', 'ovm_report_rerun',
  'ovm_report_statistics_tab', 'ovm_restore_defaults', 'ovm_stats', 'ovm_stats_cat',
  'ovm_stats_disabled', 'ovm_summary', 'package', 'package_blue', 'package_gray', 'param_obj',
  'passed_sts', 'pin', 'port_buffer_i_obj', 'port_buffer_o_obj', 'port_event_io_obj',
  'port_event_i_obj', 'port_event_o_obj', 'port_interface_i_obj', 'port_interface_o_obj',
  'port_method_i_obj', 'port_method_o_obj', 'port_simple_io_obj', 'port_simple_i_obj',
  'port_simple_o_obj', 'power_domain', 'power_domains', 'power_domain_old',
  'predefined_constructor_obj', 'predefined_event_obj', 'predefined_field_obj',
  'predefined_method_obj', 'predefined_sln_action_obj', 'predefined_sln_component_obj',
  'predefined_sln_token_obj', 'predefined_struct_gray_obj', 'predefined_struct_obj',
  'predefined_task_obj', 'predefined_unit_gray_obj', 'predefined_unit_instance_obj',
  'predefined_unit_obj', 'prepend_library', 'prepend_package', 'preproc_define',
  'preproc_define_as', 'preproc_define_as_computed', 'preproc_define_as_computed_inst',
  'preproc_define_as_inst', 'preproc_define_inst', 'preproc_directive', 'preproc_ifdef',
  'preproc_ifdef_gray', 'preproc_undefine', 'presentation-categorized', 'preview', 'pre_waiver',
  'primitive_gray_obj', 'primitive_instance_obj', 'primitive_obj', 'procedure_obj', 'profiler',
  'program_gray_obj', 'program_instance_obj', 'program_obj', 'project', 'project_explorer_nodes',
  'property_obj', 'pss_action_handle_field', 'pss_activity', 'pss_component_instance',
  'pss_debug_target', 'pss_exec_block', 'pss_file_obj', 'pss_lock_resource', 'pss_perspective',
  'pss_pool_of_buffer', 'pss_pool_of_resource', 'pss_pool_of_state', 'pss_pool_of_stream',
  'pss_search', 'pss_share_resource', 'pss_struct_buffer', 'pss_struct_buffer_extend',
  'pss_struct_resource', 'pss_struct_resource_extend', 'pss_struct_state',
  'pss_struct_state_extend', 'pss_struct_stream', 'pss_struct_stream_extend', 'pss_symbol',
  'pvlog_file_linked_obj', 'pvlog_file_obj', 'pvlog_file_obj_black_transparent', 'quick_query',
  'quick_run', 'randomize_with', 'reapply_waivers', 'rebuild', 'rebuild_checks', 'rebuild_ext',
  'rebuild_int', 'rebuild_tests', 'refactoring_connect', 'refresh', 'refresh_template', 'ref_port',
  'remove_correction', 'report_issue', 'resource_monitor_dark', 'resource_monitor_light',
  'restart_simulation', 'resume', 'resume_simulation', 'retention_rule', 'retention_rules',
  'reverse_order', 'saveAs', 'saved_search', 'script_refactoring', 'sdl_agent_extend',
  'sdl_agent_obj', 'sdl_file_obj', 'sdl_perspective', 'sdl_role_obj', 'sdl_scenario_obj', 'search',
  'search_decl_obj', 'search_next_a', 'search_prev_a', 'search_rw_hit', 'search_r_hit',
  'search_w_hit', 'segment_edit', 'separator', 'sequence_item_obj', 'sequence_obj',
  'sequence_tree', 'set_active_build_config', 'set_active_test_file', 'set_incdir',
  'set_test_file', 'set_top_file', 'shad_co', 'show-hide-unnamed_block', 'showLegend',
  'show_1_level', 'show_hide_ports', 'show_log', 'show_predefined', 'show_public', 'show_report',
  'show_side_effects', 'signal_groups', 'simpletype_obj', 'sln_action_extend', 'sln_action_obj',
  'sln_component_extend', 'sln_component_instance_obj', 'sln_component_obj',
  'sln_executable_instance_obj', 'sln_file_gray_obj', 'sln_file_linked_obj', 'sln_file_obj',
  'sln_file_obj_black_transparent', 'sln_perspective', 'sln_place_instance_obj', 'sln_search',
  'sln_thread_instance_obj', 'sln_token_extend', 'sln_token_obj', 'smartmode_co', 'source_editor',
  'source_format', 'stack_trace', 'stepinto', 'stepover', 'stepreturn', 'struct_extend',
  'struct_extend_gray_obj', 'struct_gray_obj', 'struct_obj', 'struct_when', 'struct_when_gray_obj',
  'sub_co', 'super_co', 'suspend', 'sv_interp', 'swap', 'synced', 'synced_lr', 'synced_lr2',
  'synced_rl', 'synced_rl2', 'sync_br', 'sync_db_dark', 'sync_db_light', 'sync_scroll', 'table',
  'task_obj', 'template', 'templates', 'template_category', 'template_obj', 'terminate',
  'terminate_enable', 'testdebug_build_phase', 'testrun', 'testrun_build_phase', 'thread_running',
  'thread_suspended', 'trace', 'trace_br', 'trace_content_as_list', 'trace_drive',
  'trace_drive_and_load', 'trace_in_full_hierarchy', 'trace_load', 'trace_show_path',
  'trace_show_root', 'trace_why_port_connection', 'trace_why_readers_header',
  'trace_why_reader_match', 'trace_why_writers_header', 'trace_why_writer_match', 'transparent',
  'tsearch_dpdn_obj', 'types', 'type_extend_obj', 'type_obj', 'type_param_obj', 'unit_extend',
  'unit_extend_gray_obj', 'unit_gray_obj', 'unit_instance_obj', 'unit_obj', 'unit_when',
  'unit_when_gray_obj', 'unknown_sts', 'user_account', 'uvm', 'uvm_browser', 'uvm_compliance',
  'uvm_field_corrupted', 'uvm_field_warning', 'uvm_lint_shortcut', 'variable_obj',
  'verification_hierarchy', 'verification_hierarchy_top', 'vhdl_perspective', 'vhdl_search',
  'virtual_interface', 'vlog_file_gray_obj', 'vlog_file_linked_obj', 'vlog_file_obj',
  'vlog_file_obj_black_transparent', 'vlog_perspective', 'vlog_search', 'vsif_file_obj',
  'vsof_file_obj', 'waive', 'waivers', 'warning_alt_obj', 'warning_sts',
  'wave-view-signals-panel-detach', 'wave_add', 'wave_add_all', 'wave_file', 'wave_file_pin',
  'wave_new_group', 'whats_new', 'wire_obj', 'XMLFile', 'xvm_class_component_obj',
  'xvm_component_instance_factory_override_obj', 'xvm_component_instance_obj',
  'xvm_object_instancet_obj', 'xvm_register', 'xvm_registers_block', 'xvm_root_obj',
  'xvm_test_obj', 'zoom_to_fit_cursors',
  'count_resources', 'message_error', 'new_empty_file', 'new_project', 'new_template_component',
  'newdtd_wiz', 'terminal_view', 'to_spaces', 'UserAccount',
  'create_linked_folder_wiz', 'ext_tools_wiz', 'html_export', 'html_export_wizard', 'lint_wizard',
  'new_diagram_wiz', 'new_empty_file_wiz', 'new_project_wiz', 'ovm_report_architecture_button',
  'ovm_report_checks_button', 'ovm_report_export_open_html_button', 'ovm_report_open_html_button',
  'ovm_report_statistics_button', 'ovm_report_waivers_button', 'report_issue_title',
  'waivers_wizard',
];

/// 16 px wizard icons of the Eclipse SDK and PDE, loaded by the path they ship at. Each shows a
/// pack icon.
const _eclipseWizardImages = [
  'icons/full/etool16/exportapp_wiz.png', 'icons/full/etool16/exportjar_wiz.png',
  'icons/full/etool16/exportrunnablejar_wiz.png', 'icons/full/etool16/importjar_wiz.png',
  'icons/full/elcl16/newstream_wiz.png', 'icons/etool16/new_target_wiz.png',
  'icons/etool16/newcatdef_wiz.png', 'icons/etool16/newefix_wiz.png', 'icons/etool16/newexp_wiz.png',
  'icons/etool16/newexpfile_wiz.png', 'icons/etool16/newexprj_wiz.png',
  'icons/etool16/prd_config_wiz.png', 'icons/etool16/script_wiz.png', 'newcss_wiz',
];

/// Wizard images the Eclipse SDK and PDE ship only as page banners (75x66 under `wizban/`). A
/// banner keeps its own artwork, so the pack draws none of them.
const _eclipseWizardBanners = [
  'cleanmanifest_wiz', 'cleanup_wiz', 'coderefact_wiz', 'compunitrefact_wiz', 'convjpprj_wiz',
  'debug_wiz', 'defcon_wiz', 'edtsrclkup_wiz', 'exp_deployfeat_wiz', 'exp_deployplug_wiz',
  'export_javadoc_wiz', 'exportpref_wiz', 'extractsupertype_wiz', 'extstr_wiz', 'fieldrefact_wiz',
  'fixdepr_wiz', 'imp_extfeat_wiz', 'imp_extplug_wiz', 'importpref_wiz', 'importproj_wiz',
  'jarToPlugin_wiz', 'jar_pack_wiz', 'java_app_wiz', 'java_attach_wiz', 'java_workingset_wiz',
  'methrefact_wiz', 'migrate_30_wiz', 'packrefact_wiz', 'product_wiz', 'profile_wiz', 'pullup_wiz',
  'refactor_wiz', 'replacejar_wiz', 'run_wiz', 'saveas_wiz', 'schema_wiz', 'target_wiz',
  'typerefact_wiz', 'workset_wiz', 'xhtml_wiz',
];

/// Image names of a Java IDE's Maven, Gradle, Ant, JUnit, Markdown, server and container tooling,
/// read live from its New menu and wizards, Package Explorer, editors and views, and from its
/// plugins for the states a test run or build shows. Each shows a pack icon in the set's style.
const _javaIdeToolingImages = [
  'ant_view', 'api_tools', 'build_scan', 'build_scan_disabled', 'bytecodeview',
  'cancel_build_execution', 'cfilter', 'compare', 'consoles_view', 'creation_wiz', 'ctx_help_wiz',
  'dbgroup_obj', 'ds_wizard_obj', 'editor-icon', 'editor-pom', 'executions_view', 'faillist',
  'failures', 'faulty_project', 'gradle_file', 'import_m2_project', 'interest-folding', 'julaunch',
  'junit', 'juniterr', 'juniterrq', 'junitsucc', 'junitsuccq', 'launch_config', 'link_to_selection',
  'maven_indexes', 'mock-repository', 'monitorView', 'new_ant_project', 'new_cheatsheet_wiz',
  'new_m2_project', 'new_testsuite', 'newcompact_wiz', 'newprj-wiz', 'operation_failure',
  'operation_inprogress', 'operation_skipped', 'operation_success', 'operation_test_err_output',
  'operation_test_output', 'project_hierarchy', 'relaunchf', 'remove_all_pages', 'remove_page',
  'repositories-blue', 'rerun', 'rerun_failed_tests', 'run_config_arguments',
  'run_config_gradle_distribution', 'run_config_tasks', 'run_tasks', 'servers_view', 'sort_by_type',
  'sort_by_visibility', 'stackframe', 'stkfrm_obj', 'switch_page', 'task-group', 'task-list',
  'task_disabled', 'task_private', 'task_project', 'task_project_private', 'tasks_view',
  'test_launch_config', 'testassumptionfailed', 'testerr', 'testfail', 'testfile_obj', 'testhier',
  'testignored', 'testok', 'toc_wiz', 'tsuite', 'tsuiteerror', 'tsuitefail', 'tsuiteok',
  'tsuiterun', 'webresources16', 'wiz_new_server',
];

/// The Maven images among [_javaIdeToolingImages]: each draws Maven's M, so a Maven project or pom
/// reads apart from a Java project or plain XML file.
const _mavenToolingImages = ['new_m2_project', 'editor-pom', 'import_m2_project', 'maven_indexes'];

/// The image names of a desktop charting application's views, read live from its toolbars, view tabs
/// and trees, including the SVG icons it rasterizes itself (named after the bundled file their pixels
/// come from). Each shows a pack icon in the set's style.
const _chartAppImages = [
  'add_att', 'adjustChromatograms', 'alignChromatograms', 'arrowDown', 'arrowLeft', 'arrowRight',
  'arrowUp', 'backfolding', 'baseline', 'baselineDelete', 'baselineSnip', 'bitmap', 'camera',
  'caseSensitive', 'chartLegendMarker', 'chartRangeSelector', 'checked', 'chromatogram-msd',
  'chromatogram-wsd', 'chromatogramFileExplorer', 'chromatogramIntegrator',
  'chromatogramOverlayDefault', 'chromatogramOverviewDefault', 'chromatogramZeroSet',
  'classifier', 'coda', 'column', 'combinedIntegrator', 'configure', 'copy-clipboard', 'csv',
  'delete', 'delete_all', 'delete_all_identifications', 'delete_peaks', 'deletePeakIntegrations',
  'denoising', 'deselected', 'detectionTypeScanBB', 'drive', 'durbin_watson', 'edit', 'editEntry',
  'error_log', 'execute', 'execute_add', 'expand_all', 'external_browser', 'file',
  'folder_opened', 'grid', 'identify_massspectrum', 'import', 'integrationResults',
  'internalStandardsDefault', 'ion', 'labels', 'mappings', 'massSpectrumLibrary',
  'measurementResults', 'message_info', 'method', 'methodAdd', 'methodCopy', 'methodDelete',
  'methodEdit', 'methodRecord', 'new', 'new_persp', 'nist', 'nist_peaks', 'normalizer',
  'normalizerMean', 'normalizerMedian', 'normalizerUnitSum', 'parrot', 'pdf', 'peakdetector',
  'peakdetectorDeconvolution', 'peakIntegrator', 'peakIntegratorMax', 'peaks', 'pinTarget',
  'plugin', 'position', 'preferences', 'print', 'r', 'ratingBad', 'ratingGood', 'redo', 'refresh',
  'reset', 'reset-selection', 'resetSelected', 'restrict_range', 'retentionIndex',
  'sample-calibration', 'save_edit', 'saveall_edit', 'saveas_edit', 'savitzkygolay',
  'scanDensity', 'scanremover', 'search', 'selectedPeaksDefault', 'selectedScansActive',
  'selectedScansDefault', 'sequenceListDefault', 'seriesMarker', 'set_range',
  'shrinkChromatograms', 'snipMassSpectrumPeaks', 'stop', 'stretchChromatograms',
  'subtractScanDefault', 'sumareaIntegrator', 'tag', 'target', 'targets', 'template', 'tex',
  'transfer', 'types', 'uncheckAll', 'undo', 'unknown', 'vectorDocument', 'view_menu', 'wnc',
  'xmldoc', 'yellow_arrow_left', 'yellow_arrow_right',
];

/// The image names of an embedded-development IDE's main toolbar and Help menu, read live. Each
/// shows a pack icon in the set's style.
const _embeddedIdeToolbarImages = ['informationcenter', 'tutorialVideo'];

/// The image names of a recipe manager's own bundle, which its views and toolbars load by file. Each
/// shows a pack icon in the set's style. Brand logos are left out.
const _recipeAppImages = [
  '002_editor_recipe_editor_16', 'Search', 'add', 'arrow-down', 'arrow-left', 'arrow-right',
  'arrow-up', 'cancel icon', 'cancel-icon', 'capture-medium', 'capture-small', 'checked',
  'delete icon', 'icon_add_photo', 'icon_add_video', 'icon_auto16', 'icon_back_32',
  'icon_back_32_11', 'icon_book_default', 'icon_brands_16', 'icon_brands_16_11',
  'icon_capture_32_11', 'icon_catagories_16_11', 'icon_catagories_32_11', 'icon_change_theme_13',
  'icon_chapter_16', 'icon_chapter_16_11', 'icon_clipboard_16', 'icon_close_16',
  'icon_close_16_11', 'icon_close_32', 'icon_close_32_11', 'icon_collapse_all_16',
  'icon_collapse_all_16_11', 'icon_convert_to_volume', 'icon_convert_to_weight',
  'icon_cookbook_16', 'icon_cookbook_16_11', 'icon_copy_16', 'icon_copy_16_11', 'icon_crop',
  'icon_delete_16', 'icon_delete_16_11', 'icon_edit_16', 'icon_edit_recipe', 'icon_email_13',
  'icon_email_16', 'icon_email_32', 'icon_email_64', 'icon_embed', 'icon_embed_13',
  'icon_export_16', 'icon_favorites_16', 'icon_favorites_32', 'icon_foods_16', 'icon_foods_16_11',
  'icon_forward_32', 'icon_forward_32_11', 'icon_go_16', 'icon_groups_16', 'icon_help_13',
  'icon_home_16', 'icon_home_32', 'icon_home_32_11', 'icon_home_64', 'icon_imperial_16',
  'icon_info_16', 'icon_kitchenview_16', 'icon_kitchenview_20', 'icon_label_16', 'icon_library_16',
  'icon_library_16_11', 'icon_library_32_11', 'icon_link', 'icon_list_32_11', 'icon_menus_16',
  'icon_menus_16_11', 'icon_menus_32', 'icon_menus_32_11', 'icon_metric_16', 'icon_newrecipe_16',
  'icon_newrecipe_16_11', 'icon_newrecipe_32', 'icon_newrecipe_32_11', 'icon_newtab_32',
  'icon_next_16', 'icon_nutrition_16', 'icon_nutrition_32', 'icon_nutrition_32_11',
  'icon_parital_20', 'icon_paste_16', 'icon_paste_16_11', 'icon_print_16', 'icon_print_32',
  'icon_print_32_11', 'icon_private_20', 'icon_publish_20', 'icon_publish_partial_20',
  'icon_publish_private_20', 'icon_publish_share_20', 'icon_recipe_20', 'icon_recipes_16',
  'icon_recipes_16_11', 'icon_recipes_16_photo', 'icon_recipes_16_video', 'icon_recipes_32',
  'icon_recipes_32_11', 'icon_rotate_left', 'icon_rotate_right', 'icon_save_16', 'icon_save_32',
  'icon_save_32_11', 'icon_save_new_16', 'icon_scan_16', 'icon_search_16', 'icon_search_32',
  'icon_search_32_11', 'icon_settings', 'icon_share_20', 'icon_shopping-list_16',
  'icon_shopping-list_32', 'icon_shopping_list_settings', 'icon_shopping_list_sync',
  'icon_smart_folder_16', 'icon_smart_folder_root_16', 'icon_sort', 'icon_store_32',
  'icon_sync_16_11', 'icon_sync_32_11', 'icon_tab_32_11', 'icon_units_16', 'icon_units_16_11',
  'icon_update', 'icon_web_16', 'star_icons02', 'star_icons03', 'subtract5', 'unchecked',
  'user_profile_75',
  '000_16', '000_action__32', 'form_banner', 'generic-cookbook', 'icon_dummy', 'icon_tool_clear',
  'icon_tool_cooktime', 'icon_tool_description', 'icon_tool_directions', 'icon_tool_done',
  'icon_tool_editimage', 'icon_tool_ingredients', 'icon_tool_name', 'icon_tool_photo',
  'icon_tool_preptime', 'icon_tool_servings', 'icon_tool_yield',
  'recipe-thumbnail-placeholder_320', 'transparent_black_256',
];

/// The image lists loaded by bare name, keyed by what each test calls its images.
const _bareImageNames = {
  'a charting application image': _chartAppImages,
  'an embedded IDE toolbar image': _embeddedIdeToolbarImages,
  'a recipe manager image': _recipeAppImages,
};

/// Images a microcontroller IDE shows: its own bundles' (views, debug launch tabs, trace and register
/// views) and the platform ones on its screens, loaded by path. Each shows a pack icon; brand logos
/// are left out.
const _mcuIdeIconFiles = [
  '102', 'add_att', 'algorithm', 'alignheight', 'array_icon', 'arraypartition_obj', 'arrow_right',
  'asm_icon', 'bitfield', 'capturescreen', 'chip', 'chip_erase', 'chip_program',
  'chip_program_old', 'circulationarrows', 'clanbomber', 'clear', 'config', 'config-category',
  'config-tool', 'configure', 'console', 'console_view', 'convert_c_cpp', 'convert_cpp_c', 'cpu',
  'CPU', 'Datatrace_timeline', 'dead', 'debugger_tab', 'debugt_obj', 'debugts_obj', 'debugtt_obj',
  'delete', 'delete_exc', 'dts_icon', 'duplicate', 'dynamic', 'error', 'error_icon', 'false',
  'fault_not_set', 'fault_set', 'favorite_star', 'function', 'generatecode', 'gray_arrow',
  'green_arrow', 'ihigh_obj', 'include_obj', 'info', 'info_icon', 'informationcenter',
  'insp_sbook', 'interpretation', 'IO', 'kcmprocessor', 'ldscript_icon', 'led_off', 'led_on',
  'lock_co', 'memory_mode', 'memory_view', 'monitorexpression_tsk', 'new', 'newmngc_app',
  'newmngcc_app', 'nostackusage', 'object', 'periph', 'periph_group', 'pin', 'read_obj', 'rec16',
  'rec32', 'refresh', 'refresh_icon', 'register', 'register_autoupdate', 'rem_all_co', 'rem_co',
  'rxBuffer_empty', 'sample', 'section_mode', 'selected_field',
  'selected_peripheral_reggroup', 'selected_register', 'selected_restart', 'stackframe',
  'startup_tab', 'static', 'SWV_Exception_spreadsheet', 'SWV_spreadsheet',
  'SWV_statistical_profiling', 'taskrun', 'term_restart', 'time_obj', 'time_zoom_in',
  'time_zoom_out', 'title_disable', 'title_enable', 'trace', 'true', 'tutorialVideo',
  'unselected_field', 'unselected_peripheral_reggroup', 'unselected_register',
  'unselected_restart', 'var_aggr', 'var_pointer', 'variable_view', 'view_icon', 'warning_icon',
  'watch_exp', 'watchlist_view', 'x10', 'x16', 'x2', 'y_increase', 'y_reduce',
];

/// Images a database IDE shows, from its own bundles (SVG and bitmap files loaded by path) and the
/// platform ones it can show. Each shows a pack icon; database vendor logos are left out.
const _databaseIdeIconFiles = [
  'abc', 'accept', 'add', 'add-disabled', 'admin', 'advanced_mode', 'ai', 'ai-chat-send',
  'align_to_center', 'align_to_left', 'align_to_right', 'alignbottom_d', 'aligncenter',
  'aligncenter_d', 'alignleft_d', 'alignmid', 'alignmid_d', 'alignright', 'alignright_d',
  'aligntop', 'aligntop_d', 'any', 'apply_rescript_wiz', 'argument', 'arrangeall',
  'arrangeselected', 'array', 'arrow16', 'arrow24', 'arrow_bottom', 'arrow_down', 'arrow_left',
  'arrow_left_all', 'arrow_reset', 'arrow_right', 'arrow_right_all', 'arrow_top', 'arrow_up',
  'association', 'asterisk', 'attach', 'attribute', 'auto_save', 'aux_tabs_bottom_beside_code',
  'aux_tabs_bottom_with_results', 'aux_tabs_right_beside_code', 'aux_tabs_right_with_results',
  'back', 'backward_nav', 'binary', 'bkmrk_nav', 'block_selection', 'bookmark', 'bookmark_folder',
  'boolean', 'browser', 'bufferpool', 'bullet_black', 'bullet_green', 'bullet_red', 'bullet_star',
  'cancel', 'chart_bar', 'chart_curve', 'chart_line', 'chart_pie', 'checkboxenabledoff',
  'checkboxenabledon', 'checked', 'checked_null', 'class', 'clean', 'clock_play', 'clock_stop',
  'close', 'close_replace', 'cloud', 'code', 'collapse', 'collapse_all', 'collapsed', 'column',
  'columns', 'command_link', 'commit', 'compare', 'compile', 'compile_log', 'config_table',
  'configuration', 'confirm', 'connect', 'connection_profile', 'connections', 'console_view',
  'constraint', 'content_assist_cue', 'copy', 'copy_edit', 'create', 'create_rescript_wiz', 'csv',
  'csv_icon', 'csv_icon_big', 'cursor', 'custom', 'custom_mode', 'cut', 'dashboard',
  'dashboard_folder', 'data', 'data_file', 'data_type', 'database', 'database_category',
  'database_connect', 'database_icon', 'database_icon_big', 'database_navigator',
  'database_shared', 'database_type', 'databases', 'datetime', 'dbf_icon', 'dbf_icon_big',
  'delete', 'derived_column', 'details', 'disconnect', 'document', 'dots_button',
  'download', 'dragHandle', 'dragHandle-rotated', 'driver_manager', 'drop_down', 'dup_allowed',
  'dup_restricted', 'edit', 'edit_column', 'edit_database', 'edit_location_next',
  'edit_location_previous', 'edit_table', 'erase', 'erd', 'erd_folder', 'error', 'error_small',
  'error_tiny', 'event', 'existing', 'expand', 'expand_all', 'expanded', 'export',
  'fastview_restore', 'file', 'filter', 'filter_add', 'filter_all', 'filter_apply',
  'filter_clipboard', 'filter_config', 'filter_connected', 'filter_connections',
  'filter_containers', 'filter_input', 'filter_objects', 'filter_reset', 'filter_save',
  'filter_value', 'find', 'find_all', 'find_and_replace', 'find_next', 'find_prev', 'find_text',
  'fit_window', 'fldr_obj', 'folder', 'folder_add', 'folder_admin', 'folder_closed',
  'folder_constraint', 'folder_database', 'folder_group', 'folder_info', 'folder_key',
  'folder_link', 'folder_open', 'folder_schema', 'folder_table', 'folder_user', 'folder_view',
  'foreign_key', 'foreign_key_column', 'forward', 'forward_nav', 'function', 'global_profile',
  'goto_input', 'grid', 'group', 'group_attributes', 'help', 'hide_all_details', 'history_view',
  'home', 'html', 'image', 'import', 'index', 'info', 'info_small', 'install_wiz',
  'internal_browser', 'jar', 'java_class', 'java_interface', 'job', 'job_log', 'job_schedule',
  'json', 'key', 'last_edit_location', 'layer_grid', 'layers', 'layout', 'layout_save', 'ldap',
  'library', 'link', 'link2', 'link_to_editor', 'load', 'lob', 'lock', 'locked', 'manage_database',
  'mapping', 'march_regex', 'markdown', 'marquee16', 'marquee24', 'marquee_nodes16',
  'marquee_nodes24', 'marquee_wires16', 'marquee_wires24', 'match_case', 'match_in_selection',
  'match_word', 'matchheight', 'matchheight_d', 'matchsize', 'matchsize_d', 'matchwidth',
  'matchwidth_d', 'meta_key_na', 'meta_key_ok', 'meta_key_virt', 'meta_table_na', 'metadata',
  'mic_off', 'mic_on', 'minimap', 'move', 'move_down', 'move_down_disabled', 'move_up_disabled',
  'new_object', 'new_persp', 'nickname', 'note', 'notification-close', 'notification-close-active',
  'number', 'object', 'object_add', 'object_refresh', 'object_remove', 'odbc_icon',
  'odbc_icon_big', 'ok_mark', 'open', 'open_external', 'open_history', 'open_replace',
  'original_size', 'package', 'page', 'page_data_grid', 'page_data_grid_locked', 'page_error',
  'page_explain_plan', 'page_output', 'page_output_alert', 'page_stack', 'pages', 'palette',
  'palette_layout', 'panel_aggregate', 'panel_customize', 'panel_grouping', 'panel_metadata',
  'panel_references', 'panel_value', 'parameter', 'parameter_db', 'partition', 'paste', 'percent',
  'permissions', 'picture', 'picture_save', 'pin', 'pinned', 'present_checked',
  'present_checked_null', 'present_unchecked', 'print', 'problems_view', 'procedure',
  'progress_none', 'progress_view', 'project', 'project_add', 'projects', 'properties',
  'properties_view', 'qm', 'question', 'question_small', 'quick_search', 'readonly',
  'readonly_resources', 'reconnect', 'recreate', 'recycle_bin', 'redo', 'reference', 'refresh',
  'remoteServer', 'remove', 'remove_highlighting', 'rename', 'repl_start', 'repl_stop', 'replace',
  'replace_all', 'required_field_cue', 'reset', 'resource_persp', 'resultset_count',
  'resultset_fetch_all', 'resultset_fetch_page', 'resultset_first', 'resultset_last',
  'resultset_next', 'resultset_previous', 'resultset_refresh', 'revert', 'revert_wiz', 'robot',
  'rocket', 'role', 'rollback', 'rotate', 'rotate_left', 'rotate_right', 'row_add', 'row_copy',
  'row_delete', 'row_edit', 'rowid', 'ruler_position', 'run', 'save', 'save_as', 'save_external',
  'save_to_database', 'saveall', 'scheduled_program', 'scheduler', 'schema', 'schema_shared',
  'schema_system', 'schema_util', 'script', 'script_folder', 'scripts', 'search', 'security',
  'select', 'separator_h', 'separator_v', 'sequence', 'server', 'servers', 'sessions', 'shell',
  'show_all_details', 'show_history_wiz', 'show_main_details', 'show_whitespace_chars',
  'simple_mode', 'snowflake', 'software_install', 'software_update', 'sort', 'sort_config',
  'sort_decrease', 'sort_increase', 'sort_unknown', 'sources', 'split_horizontal',
  'split_vertical', 'sql', 'sql-generate', 'sql_analyse', 'sql_cancel', 'sql_console', 'sql_copy',
  'sql_exec', 'sql_exec_native', 'sql_exec_new', 'sql_inspector', 'sql_move',
  'sql_multiple_results_per_tab_false', 'sql_multiple_results_per_tab_true', 'sql_plan',
  'sql_preview', 'sql_script', 'sql_script_create', 'sql_script_exec', 'sql_script_exec_new',
  'sql_script_recent', 'sql_table', 'sql_text', 'sql_validate', 'stop', 'storage_group', 'string',
  'struct', 'style_bold', 'style_italic', 'style_paragraph_center', 'style_paragraph_left',
  'style_paragraph_ltr', 'style_paragraph_right', 'style_paragraph_rtl', 'style_underline', 'sum',
  'sync_connection', 'synch_synch', 'synonym', 'table', 'table_add', 'table_alias', 'table_export',
  'table_external', 'table_import', 'table_index', 'table_link', 'table_shared', 'tablespace',
  'target_error', 'task', 'task_create', 'task_edit', 'task_list', 'tasks_tsk', 'templates_view',
  'text', 'textfield', 'toggle_outline', 'tools', 'trigger', 'tsearch_obj', 'tunnel', 'tunnel2',
  'txn_auto', 'txn_log', 'txn_manual', 'udf', 'udt', 'unchecked', 'undo', 'undo_edit', 'ungroup',
  'unifieddiff_co', 'uninstall_wiz', 'unique_constraint', 'unknown', 'unlocked', 'unpin',
  'unpinned', 'update_wiz', 'user', 'uuid', 'variable', 'variable2', 'view', 'view_menu',
  'view_shared', 'warning', 'warning_small', 'warning_tiny', 'wordwrap', 'wrapper', 'xml', 'zoom',
  'zoom_in', 'zoom_out',
];

/// Images a visual designer IDE shows, from its own bundles (bitmap files loaded by path). Each
/// shows a pack icon; the product's logos and its transparent placeholders are left out.
const _designerIdeIconFiles = [
  'accordion', 'activate_solution', 'active_release', 'add_as_module', 'add_bookmark', 'advanced',
  'advanced_serverproperties', 'aggregates', 'aichat', 'alignbottom', 'aligncenter', 'alignleft',
  'alignmid', 'alignright', 'aligntop', 'all_packages', 'alltopics', 'anchor', 'api_explorer',
  'application', 'arrow_orange_24px', 'average_aggregates', 'back-to-annotation',
  'back-to-last-edit', 'backward_nav', 'bean', 'bean16', 'bhdropdownlisticon',
  'block_selection_mode', 'blueprint', 'bookmarks', 'breakpoint', 'breakpoint_view',
  'bring_forward', 'bring_to_front', 'brkp_grp', 'brkp_type', 'build_all', 'button', 'button16',
  'calendar', 'calendar16', 'call_hierarchy', 'callees', 'callers', 'check_disabled_off',
  'check_for_updates', 'check_null', 'check_off', 'check_on', 'checkbox', 'checks', 'checks16',
  'circle', 'class', 'clear', 'clear_console', 'clientutils', 'collapse_tree', 'collapseall',
  'colorchooser', 'column', 'columnaggr', 'columncalc', 'combo', 'combo16', 'combobox',
  'commandconsole', 'community', 'component_decorator', 'components_package', 'console',
  'constant', 'constructor', 'controller', 'copy_edit', 'correction_change', 'cut_edit',
  'database_manager', 'database_srv', 'datasources', 'day_obj', 'ddown', 'debug', 'debugt_obj',
  'delete', 'dependency', 'designer', 'designer_private', 'designer_protected', 'designer_public',
  'det_pane_hide', 'developer_bridge', 'disconnect', 'distribute_hcenters', 'distribute_hspace',
  'distribute_leftward', 'distribute_upward', 'distribute_vcenters', 'distribute_vspace',
  'doc_rtf', 'downgrade', 'drop_to_frame', 'duplicate_form', 'duplicate_server', 'element',
  'elements', 'email', 'events_manager', 'exception', 'expandall', 'expandall_', 'explorer',
  'export', 'expressions', 'extension128', 'extension16', 'extension32', 'extension64',
  'extension_wizard', 'extension_x_wizard', 'fa-fa-eye', 'fa-fa-gear', 'fa-fa-pencil',
  'fa-fa-trash', 'favorite', 'field_wizard', 'file_obj', 'filter', 'footer', 'footer16', 'form',
  'form_component', 'form_hierarchy', 'form_method', 'form_variable', 'formcomponent', 'forms',
  'forum', 'forward-to-annotation', 'forward_nav', 'foundset', 'foundset_method', 'function',
  'global_method', 'global_relation', 'global_relation_private', 'global_relation_protected',
  'globals', 'gotoobj_tsk', 'gray_dot', 'grid', 'group', 'header', 'header16', 'headertitle',
  'headertitle16', 'help_contents', 'help_search', 'hide_classes', 'hide_elements',
  'hide_inherited', 'hide_method', 'hide_parts', 'hide_variables', 'highlight', 'history',
  'history_list', 'history_nav', 'hline', 'home', 'html_area', 'i18n', 'i18n_ext',
  'icons-18-white-alert', 'icons-18-white-arrow-d', 'icons-18-white-arrow-l',
  'icons-18-white-arrow-r', 'icons-18-white-arrow-u', 'icons-18-white-back',
  'icons-18-white-check', 'icons-18-white-delete', 'icons-18-white-forward', 'icons-18-white-gear',
  'icons-18-white-grid', 'icons-18-white-home', 'icons-18-white-info', 'icons-18-white-minus',
  'icons-18-white-plus', 'icons-18-white-refresh', 'icons-18-white-search', 'icons-18-white-star',
  'image_wizard', 'IMG16', 'import', 'import_breakpoints', 'import_dir', 'import_folder',
  'import_launch_config', 'import_preferences', 'import_projectset', 'import_zip', 'index', 'info',
  'insetlist', 'insetlist16', 'install_new_software', 'install_wiz', 'installation_details',
  'interactive_console', 'javascript_search', 'jexception_obj', 'js', 'js_file', 'jslibarray',
  'jslibfolder', 'jslibstring', 'json', 'jsunit', 'junit', 'label', 'label16', 'launch',
  'launch_last_tool', 'launch_mobile', 'launch_ng', 'launch_web', 'layout', 'layout_decorator',
  'layoutcontainer', 'link_to_editor', 'list_countbubble', 'list_orange_24px', 'listbox',
  'listform', 'lock', 'magnify_font', 'mark_occurrences', 'maximize', 'media', 'media_folder',
  'method', 'method_default', 'method_private', 'method_protected', 'method_public', 'minimize',
  'mobile', 'mobile_unit_tests', 'module', 'modules', 'more', 'move_code', 'move_form',
  'move_sample', 'navigator_view', 'never_translate', 'new', 'new_form_component',
  'new_form_method', 'new_form_variable', 'new_form_wizard', 'new_global_method',
  'new_global_variable', 'new_method_wizard', 'new_project', 'new_relation_wizard', 'new_scope',
  'new_server', 'new_solution_wizard', 'new_style_wizard', 'new_valuelist_wizard', 'newrelation',
  'newvaluelist', 'next_edit_pos', 'next_nav', 'ng_component', 'ng_components', 'ng_export',
  'ng_module', 'ng_services', 'notification-close', 'notification-close-active', 'number',
  'object', 'open', 'open_console', 'open_debug_client', 'open_perspective', 'open_projects',
  'open_server', 'open_type', 'openvaluelist', 'outline', 'page_setup', 'parts', 'password',
  'password16', 'password_field', 'paste_edit', 'pin', 'pin_console', 'pin_view', 'place_button',
  'place_hline', 'place_label', 'place_ng_component', 'place_split', 'place_tabs',
  'place_textfield', 'place_vline', 'play_orange_24px', 'plugin', 'plugins', 'portal',
  'portal_wizard', 'prev_nav', 'print', 'problems', 'problems_view_error', 'profiler_view',
  'progress', 'project', 'properties', 'publish', 'quickfix_error', 'quickfix_info',
  'quickfix_warning', 'radio_off', 'radio_on', 'radiobutton', 'radios', 'radios16', 'rectangle',
  'redo', 'reduce_font', 'refresh', 'reg_exp', 'relation', 'relation_private',
  'relation_protected', 'relations', 'release', 'reltopics', 'rem', 'rem_all', 'remove',
  'remove-all', 'remove_module', 'rename_form', 'rename_media', 'replace_server', 'replace_table',
  'resource', 'resources', 'restore', 'restore_default_value', 'resume', 'rounded_rectangle',
  'run', 'same_height', 'same_width', 'samesize', 'save', 'save-all', 'save-as', 'scopes',
  'script_unit_test', 'scroll_lock', 'search', 'search_file', 'security', 'selected_record',
  'send_backward', 'send_to_back', 'server', 'service', 'service_decorator', 'services',
  'services_package', 'servicesolution', 'show_advanced_properties', 'show_all_inherited',
  'show_categories', 'show_contents', 'show_ext', 'show_logical_structure', 'show_members',
  'show_type_names', 'skip_breakpoints', 'slider', 'snaptogrid', 'solution', 'solution_auth',
  'solution_login', 'solution_mobile', 'solution_ng', 'solution_postimport', 'solution_preimport',
  'solution_smart_only', 'solution_web_only', 'solutions', 'sort', 'special_operators',
  'special_properties', 'spinner', 'split', 'sql_editor', 'statements', 'step_into', 'step_over',
  'step_return', 'stop', 'store', 'style', 'styles', 'sum', 'suspend', 'sync_dbi', 'tab', 'table',
  'tabless', 'tabs', 'tasks', 'team_synchronizing', 'template', 'template_save', 'terminate',
  'text', 'text16', 'textarea', 'textarea16', 'textfield', 'textinput', 'th_automatic',
  'th_hierarchy', 'th_horizontal', 'th_vertical', 'theme_properties', 'tinytutorial',
  'tinytutorial2', 'tinytutorial23', 'tips-and-tricks', 'titledborder', 'trash', 'tvline',
  'typeahead', 'undo', 'ungroup', 'upgrade', 'use_step_filters', 'userandgroupsecurity', 'utils',
  'validate', 'valuelist', 'valuelist_protected', 'valuelists', 'variable_default',
  'variable_global', 'variable_private', 'variable_public', 'variable_view', 'variables', 'video',
  'videos', 'view', 'viewfs', 'vline', 'war_export', 'warning', 'watchpoint', 'webpackagemanager',
  'wiki', 'word_wrap', 'xml', 'xml-list', 'zip_package',
];

/// Read from the asset manifest: a case-insensitive file system would also find `moveToLowerList`
/// under `movetolowerlist.svg`.
Future<bool> _inPack(String name) async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  return manifest.listAssets().contains('assets/icons/$name.svg');
}

/// [replacement] is a pack SVG Evolve can draw in the theme's ink.
Future<void> _expectPackStyle(Object? replacement, String name) async {
  expect(replacement, isA<String>(), reason: '$name has a pack icon');
  final svg = replacement as String;
  expect(svg, contains('viewBox="0 0 24 24"'));
  expect(RegExp(r'#[0-9a-fA-F]{3,6}').allMatches(svg).map((m) => m[0]).toSet(),
      anyOf(isEmpty, {'#000000'}),
      reason: 'one ink colour, so the theme tints it');
  final info = await vg.loadPicture(SvgStringLoader(svg), null);
  expect(info.size, const Size(24, 24));
  info.picture.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AssetsManager.resetForTesting();
    applyConfigFlags(ConfigFlags());
  });

  for (final MapEntry(key: alias, value: icon) in _aliases.entries) {
    test('$alias shows the pack\'s $icon', () async {
      final expected = await AssetsManager.loadReplacement(icon, allowBundled: true);
      expect(expected, isA<String>(), reason: '$icon is in the pack');
      expect(await AssetsManager.loadReplacement(alias, allowBundled: true), expected);
    });
  }

  for (final name in _appIconKeys) {
    test('icon://IMG_${name.toUpperCase()} shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement(name, allowBundled: true), name);
    });
  }

  for (final file in _appIconFiles) {
    test('a bundle file named $file shows a pack icon', () async {
      final replacement = await AssetsManager.loadReplacement('icons/16x16/$file', allowBundled: true);

      expect(replacement, isA<String>(), reason: '$file has a pack icon');
      expect(replacement as String, contains('<svg'));
    });
  }

  for (final file in _idePluginIconFiles) {
    test('a plugin image named $file shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement('icons/full/obj16/$file', allowBundled: true), file);
    });
  }

  for (final file in _traceViewerIconFiles) {
    test('a trace viewer image named $file shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement('icons/obj16/$file', allowBundled: true), file);
    });
  }

  for (final file in _embeddedIdeIconFiles) {
    test('an embedded IDE image named $file shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement('icons/obj16/$file', allowBundled: true), file);
    });
  }

  for (final MapEntry(key: file, value: key) in _filesOfKeys.entries) {
    test('a bundle file named $file shows the drawing of icon key $key', () async {
      final expected = await AssetsManager.loadReplacement(key, allowBundled: true);
      expect(expected, isA<String>(), reason: '$key is in the pack');
      expect(await AssetsManager.loadReplacement('icons/16x16/$file', allowBundled: true), expected);
    });
  }

  test('the (re)start icon draws its start arrow, not an empty frame', () async {
    for (final name in ['term_restart', 'restart']) {
      final svg = await AssetsManager.loadReplacement(name, allowBundled: true) as String;
      expect(svg, contains('fill="#000000"'), reason: '$name fills its start arrow');
    }
  });

  for (final name in _ideToolIcons) {
    test('an image named $name shows a pack icon in the set\'s style', () async {
      final replacement = await AssetsManager.loadReplacement(name, allowBundled: true);

      expect(replacement, isA<String>(), reason: '$name has a pack icon');
      final svg = replacement as String;
      expect(svg, contains('viewBox="0 0 24 24"'));
      expect(RegExp(r'#[0-9a-fA-F]{3,6}').allMatches(svg).map((m) => m[0]).toSet(),
          anyOf(isEmpty, {'#000000'}),
          reason: 'one ink colour, so the theme tints it');
      final info = await vg.loadPicture(SvgStringLoader(svg), null);
      expect(info.size, const Size(24, 24));
      info.picture.dispose();
    });
  }

  for (final file in _hdlIdeIconFiles) {
    test('a hardware design IDE image named $file shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement('icons/obj16/$file.png', allowBundled: true), file);
    });
  }

  for (final name in _javaIdeToolingImages) {
    test('a Java IDE tooling image named $name shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement(name, allowBundled: true), name);
    });
  }

  for (final name in _mavenToolingImages) {
    test('a Maven tooling image named $name carries an M, as Java project images carry a J', () async {
      final svg = await AssetsManager.loadReplacement(name, allowBundled: true);
      expect(svg, isA<String>(), reason: '$name has a pack icon');
      expect(svg as String, matches(RegExp(r'<text[^>]*font-weight="bold"[^>]*>M</text>')),
          reason: 'pack letters are bold <text> glyphs, like the Java project J');
    });
  }

  for (final path in _eclipseWizardImages) {
    test('a wizard icon at $path shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement(path, allowBundled: true), path);
    });
  }

  for (final name in _eclipseWizardBanners) {
    test('the pack draws nothing for the wizard banner $name', () async {
      expect(await AssetsManager.loadReplacement(name, allowBundled: true), isNull);
    });
  }

  for (final MapEntry(key: kind, value: names) in _bareImageNames.entries) {
    for (final name in names) {
      test('$kind named $name shows a pack icon in the set\'s style', () async {
        await _expectPackStyle(await AssetsManager.loadReplacement(name, allowBundled: true), name);
      });
    }
  }

  for (final name in _mcuIdeIconFiles) {
    test('a microcontroller IDE image named $name shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement('icons/$name.gif', allowBundled: true), name);
    });
  }

  for (final name in _databaseIdeIconFiles) {
    test('a database IDE image named $name shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement('icons/tree/$name.svg', allowBundled: true), name);
    });
  }

  for (final name in _designerIdeIconFiles) {
    test('a visual designer IDE image named $name shows a pack icon in the set\'s style', () async {
      await _expectPackStyle(await AssetsManager.loadReplacement('icons/$name.png', allowBundled: true), name);
    });
  }

  test('every alias names a drawing the pack has', () async {
    for (final MapEntry(key: alias, value: icon) in AssetsManager.iconAliases.entries) {
      expect(await _inPack(icon), isTrue, reason: '$alias -> $icon');
    }
  });

  test('no alias hides a drawing the pack has under that name', () async {
    expect(await _inPack('add'), isTrue);
    for (final alias in AssetsManager.iconAliases.keys) {
      expect(await _inPack(alias), isFalse, reason: '$alias has its own SVG');
    }
  });
}
