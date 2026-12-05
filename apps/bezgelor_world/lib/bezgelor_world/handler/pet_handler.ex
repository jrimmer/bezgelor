defmodule BezgelorWorld.Handler.PetHandler do
  @moduledoc """
  The vanity pet and pet flair messages; one module per message, registered in
  `BezgelorWorld.HandlerRegistration`:

    * `Customisation` - ClientPetCustomisation (0x07ED): equip a flair
      (`BezgelorWorld.Appearance.Pets.equip_flair/3`)
    * `Rename` - ClientPathScientistSetScannerName (0x068C): name a pet
    * `Summon` - ClientSummonVanityPet (0x082F): summon the pet of a Spell4Base,
      or dismiss it when it is already out (`BezgelorWorld.Zone.AppearanceHooks.request/3`)
    * `SetStance` - ClientPetSetStance (0x068E): a class pet's stance (`BezgelorWorld.Zone.Pets.set_stance/4`)
  """

  alias BezgelorProtocol.Packets.World.ClientPet
  alias BezgelorWorld.Appearance.{Pets, Session}
  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  defmodule Customisation do
    @moduledoc false
    @behaviour BezgelorProtocol.Handler

    @impl true
    def handle(payload, state) do
      Session.run(:client_pet_customisation, ClientPet, payload, state, fn ctx, request ->
        {Pets.equip_flair(ctx.character, request, ctx.session[:entity_guid] || 0), []}
      end)
    end
  end

  defmodule Rename do
    @moduledoc false
    @behaviour BezgelorProtocol.Handler

    @impl true
    def handle(payload, state) do
      Session.run(:client_path_scientist_set_scanner_name, ClientPet, payload, state, fn ctx, request ->
        {Pets.rename(ctx.character, request, ctx.session[:entity_guid] || 0), []}
      end)
    end
  end

  defmodule SetStance do
    @moduledoc false
    @behaviour BezgelorProtocol.Handler

    @impl true
    def handle(payload, state) do
      Session.run(:client_pet_set_stance, ClientPet, payload, state, fn ctx, %{pet_id: pet_id, stance: stance} ->
        with world_id when not is_nil(world_id) <- ctx.session[:world_id],
             guid when not is_nil(guid) <- ctx.session[:entity_guid] do
          ZoneInstance.pet_set_stance({world_id, ctx.session[:instance_id] || 1}, guid, pet_id, stance)
        end

        {[], []}
      end)
    end
  end

  defmodule Summon do
    @moduledoc false
    @behaviour BezgelorProtocol.Handler

    @impl true
    def handle(payload, state) do
      Session.run(:client_summon_vanity_pet, ClientPet, payload, state, fn ctx, %{spell4_base_id: base} ->
        with world_id when not is_nil(world_id) <- ctx.session[:world_id],
             guid when not is_nil(guid) <- ctx.session[:entity_guid] do
          ZoneInstance.vanity_pet_request({world_id, ctx.session[:instance_id] || 1}, guid, base)
        end

        {[], []}
      end)
    end
  end
end
