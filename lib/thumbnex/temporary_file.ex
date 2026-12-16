defmodule Thumbnex.TemporaryFile do
  @moduledoc false

  @doc """
  Return a new, unused path in the temporary directory.
  """
  @spec path(ext :: binary()) :: binary()
  def path(ext) do
    random = :crypto.strong_rand_bytes(16) |> :binary.decode_unsigned()
    Path.join(System.tmp_dir(), "thumbnex-#{random}#{ext}")
  end

  @doc """
  Call `fun` once with a path that FFmpeg and ImageMagick read as a single file.

  They read `%d` in a path as an image sequence pattern. When that stops an existing file from being read,
  `fun` gets a temporary symlink to the file instead, and the link is removed afterwards.
  """
  @spec with_literal_path(path :: binary(), fun :: (binary() -> result)) :: result when result: term()
  def with_literal_path(path, fun) do
    if path =~ ~r/%\d*d/ and File.regular?(path) and match?({:error, _}, FFprobe.format(path)) do
      link = path(Path.extname(path))

      case File.ln_s(Path.expand(path), link) do
        :ok ->
          try do
            fun.(link)
          after
            File.rm(link)
          end

        {:error, _} ->
          fun.(path)
      end
    else
      fun.(path)
    end
  end
end
