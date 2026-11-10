using Dino;
using Dino.Entities;
using Dino.Ui;
using Gtk;
using Xmpp;

public class Dino.Ui.ViewModel.AccountPickerViewModel : Object {
    public signal void account_changed(Account account);

    public SingleSelection accounts { get; default=new SingleSelection(new GLib.ListStore(typeof(ViewModel.AccountDetails))); }
}

public void create_account_picker_view_model(Dino.Ui.ViewModel.AccountPickerViewModel view_model, StreamInteractor stream_interactor) {
    var accounts = stream_interactor.get_accounts();

    var list_model = (GLib.ListStore) view_model.accounts.model;
    list_model.remove_all();
    foreach (var account in accounts) {
        var new_account_conv = new Conversation(account.bare_jid, account, Conversation.Type.CHAT);
        list_model.append(new ViewModel.AccountDetails(account, stream_interactor));
    }

    view_model.accounts.selection_changed.connect((pos, n_items) => {
        var new_account = accounts[(int)view_model.accounts.selected];
        view_model.account_changed(new_account);
    });
}