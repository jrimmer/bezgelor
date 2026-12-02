defmodule BezgelorWorld.Mail.ExpiryTest do
  @moduledoc "What expiry does to mail, and that it is repeatable and safe."
  use ExUnit.Case, async: false

  import Ecto.Query, only: [from: 2]
  import BezgelorWorld.MailFixtures

  alias BezgelorDb.Mail, as: Db
  alias BezgelorDb.Repo
  alias BezgelorWorld.Mail
  alias BezgelorWorld.Mail.Expiry

  @moduletag :database
  # Item2 175 does not stack and carries no bind bit (mail refuses soulbound items).
  @single 175

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})
    {:ok, sender: player("Sender"), receiver: player("Receiver")}
  end

  defp expire(ids) do
    past = DateTime.add(DateTime.utc_now(), -5, :second)

    Repo.update_all(from(m in BezgelorDb.Schema.Mail, where: m.id in ^List.wrap(ids)),
      set: [expires_at: past]
    )
  end

  defp player_mail(from, to, extra \\ %{}) do
    sword = give(from, @single, 1)

    Mail.send_mail(
      ctx(from),
      Map.merge(
        %{
          name: to.character.name,
          realm: "",
          subject: "Sword",
          message: "m",
          credits: 0,
          cash_on_delivery: 0,
          delivery_speed: 0,
          mailbox_unit_id: 1,
          item_guids: [sword.id]
        },
        extra
      )
    )

    Db.list_inbox(to.character.id) |> List.last()
  end

  test "nothing expired, nothing happens", %{sender: s, receiver: r} do
    player_mail(s, r)
    assert Expiry.sweep() == []
    assert Db.count(r.character.id) == 1
  end

  test "an empty mail is deleted", %{sender: s, receiver: r} do
    {:ok, m} = Mail.send_system(r.character.id, subject: "News", message: "x")
    expire(m.id)

    assert [{:unavailable, rid, [id]}] = Expiry.sweep()
    assert {rid, id} == {r.character.id, m.id}
    assert Db.get_mail(m.id) == nil

    assert [%{event: "expired_deleted", attachments: []}] =
             Db.search_log(event: "expired_deleted")

    _ = s
  end

  test "a player's mail with an item goes back to the sender, with a new clock", %{
    sender: s,
    receiver: r
  } do
    mail = player_mail(s, r)
    expire(mail.id)

    assert effects = Expiry.sweep()
    assert {:unavailable, r.character.id, [mail.id]} in effects
    assert {:push, s.character.id, [mail.id]} in effects

    back = Db.get_mail(mail.id)
    assert back.recipient_id == s.character.id
    assert back.sender_id == r.character.id
    assert back.subject == "Expired: Sword"
    assert length(back.attachments) == 1
    assert DateTime.diff(back.expires_at, DateTime.utc_now()) > 29 * 86_400

    assert [%{event: "expired_returned", recipient_id: rid}] =
             Db.search_log(event: "expired_returned")

    assert rid == s.character.id
  end

  test "a COD that was never paid goes back without the COD", %{sender: s, receiver: r} do
    mail = player_mail(s, r, %{cash_on_delivery: 900})
    assert mail.is_cash_on_delivery
    expire(mail.id)
    Expiry.sweep()

    back = Db.get_mail(mail.id)
    assert back.recipient_id == s.character.id
    refute back.is_cash_on_delivery
    assert back.currency_amount == 0
  end

  test "mail that can't go back is deleted with its contents logged", %{receiver: r} do
    {:ok, mail} =
      Mail.send_system(r.character.id, subject: "Reward", items: [{@single, 1}], credits: 77)

    expire(mail.id)
    Expiry.sweep()

    assert Db.get_mail(mail.id) == nil

    assert [
             %{
               event: "expired_deleted",
               credits: 77,
               attachments: [%{"item_id" => @single, "quantity" => 1}]
             }
           ] =
             Db.search_log(event: "expired_deleted")
  end

  test "a returned mail that expires is not returned again", %{sender: s, receiver: r} do
    mail = player_mail(s, r)
    Mail.return_mail(ctx(r), %{mail_id: mail.id})
    expire(mail.id)
    Expiry.sweep()
    assert Db.get_mail(mail.id) == nil
  end

  test "mail the sender deleted has nobody to go back to", %{sender: s, receiver: r} do
    mail = player_mail(s, r)
    expire(mail.id)

    Repo.update_all(from(c in BezgelorDb.Schema.Character, where: c.id == ^s.character.id),
      set: [deleted_at: DateTime.utc_now()]
    )

    Expiry.sweep()
    assert Db.get_mail(mail.id) == nil
  end

  test "mail that never expires is left alone", %{receiver: r} do
    {:ok, mail} = Mail.send_system(r.character.id, subject: "Keep", expires: :never)
    assert Expiry.sweep(DateTime.add(DateTime.utc_now(), 400 * 86_400, :second)) == []
    assert Db.get_mail(mail.id)
  end

  test "a mail whose expiry was extended before the sweep got to it is left alone", %{receiver: r} do
    {:ok, mail} = Mail.send_system(r.character.id, subject: "Late", credits: 5)
    expire(mail.id)
    stale = hd(Db.expired(DateTime.utc_now()))

    Repo.update_all(from(m in BezgelorDb.Schema.Mail, where: m.id == ^mail.id),
      set: [expires_at: DateTime.add(DateTime.utc_now(), 86_400, :second)]
    )

    # the sweep re-reads the mail under its lock
    assert Db.get_mail(stale.id)
    assert Expiry.sweep() == []
    assert Db.get_mail(mail.id)
  end

  test "running the sweep twice is harmless", %{sender: s, receiver: r} do
    mail = player_mail(s, r)
    expire(mail.id)
    assert [_ | _] = Expiry.sweep()
    assert Expiry.sweep() == []
    assert Db.count(s.character.id) == 1
  end
end
