defmodule BezgelorCrypto.RC4 do
  @moduledoc """
  RC4/ARC4 stream cipher implementation.

  RC4 is a symmetric stream cipher - the same key and state is used for both
  encryption and decryption. Each cipher instance maintains state that advances
  with each byte processed, so separate instances are needed for send/receive.

  Note: The Erlang crypto state is mutable - subsequent calls to crypto_update
  advance the internal state. We return the same state reference for API
  consistency but the state is modified in-place.

  ## Usage

      # Initialize with session key
      state = BezgelorCrypto.RC4.init(session_key)

      # Encrypt data (modifies state in-place)
      {encrypted, state} = BezgelorCrypto.RC4.crypt(state, plaintext)

      # Decrypt data (same operation)
      {decrypted, state} = BezgelorCrypto.RC4.crypt(state, ciphertext)
  """

  @type t :: :crypto.crypto_state() | {:pure, byte(), byte(), tuple()}

  @doc """
  Initialize a new RC4 cipher state with the given key.

  Falls back to a pure Elixir implementation when the linked libcrypto has no
  RC4 (OpenSSL 3 without the legacy provider).
  """
  @spec init(binary()) :: t()
  def init(key) when is_binary(key) do
    # true = encrypt mode (same as decrypt for RC4)
    :crypto.crypto_init(:rc4, key, true)
  rescue
    ErlangError -> pure_init(key)
  end

  @doc """
  Encrypt or decrypt data using RC4.

  Returns the processed data and the cipher state (state is mutable).
  RC4 is symmetric - encrypt and decrypt use the same operation.
  """
  @spec crypt(t(), binary()) :: {binary(), t()}
  def crypt({:pure, _, _, _} = state, data) when is_binary(data), do: pure_crypt(state, data, [])

  def crypt(state, data) when is_binary(data) do
    result = :crypto.crypto_update(state, data)
    # State is mutable, but we return it for API consistency
    {result, state}
  end

  defp pure_init(key) do
    klen = byte_size(key)

    {s, _} =
      Enum.reduce(0..255, {List.to_tuple(Enum.to_list(0..255)), 0}, fn i, {s, j} ->
        j = rem(j + elem(s, i) + :binary.at(key, rem(i, klen)), 256)
        {swap(s, i, j), j}
      end)

    {:pure, 0, 0, s}
  end

  # Copies the 256-entry tuple per byte; fine for STS-sized packets.
  defp pure_crypt({:pure, i, j, s}, <<>>, acc),
    do: {IO.iodata_to_binary(Enum.reverse(acc)), {:pure, i, j, s}}

  defp pure_crypt({:pure, i, j, s}, <<b, rest::binary>>, acc) do
    i = rem(i + 1, 256)
    j = rem(j + elem(s, i), 256)
    s = swap(s, i, j)
    k = elem(s, rem(elem(s, i) + elem(s, j), 256))
    pure_crypt({:pure, i, j, s}, rest, [Bitwise.bxor(b, k) | acc])
  end

  defp swap(s, i, j), do: s |> put_elem(i, elem(s, j)) |> put_elem(j, elem(s, i))

  @doc """
  Encrypt data (alias for crypt/2 for clarity).
  """
  @spec encrypt(t(), binary()) :: {binary(), t()}
  def encrypt(state, data), do: crypt(state, data)

  @doc """
  Decrypt data (alias for crypt/2 for clarity).
  """
  @spec decrypt(t(), binary()) :: {binary(), t()}
  def decrypt(state, data), do: crypt(state, data)
end
