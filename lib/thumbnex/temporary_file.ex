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
  Return `path` without a leading "file:", because FFmpeg reads and writes the file "out.gif" for the path
  "file:out.gif".
  """
  @spec local_path(path :: binary()) :: binary()
  def local_path("file:" <> path), do: path
  def local_path(path), do: path

  @doc """
  Call `fun` with `path`, or with a temporary symlink to it when a `%d` in `path` stops FFmpeg from reading the file.

  FFmpeg and ImageMagick take `%d` in a path as the pattern of a numbered image sequence. A path that FFmpeg
  can read as a sequence goes to `fun` unchanged. The symlink is removed after `fun` returns or raises.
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
