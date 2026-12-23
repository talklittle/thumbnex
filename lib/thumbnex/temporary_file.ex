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
  Return an error if `path` contains a pattern that ImageMagick replaces: `%d`, `%o`, `%x`, `%[` or `%%`.
  """
  @spec check_single_file(path :: binary()) :: :ok | {:error, {binary(), exit_status :: non_neg_integer}}
  def check_single_file(path) do
    case Regex.run(~r/%(?:\d*[dox\[]|%)/, path) do
      nil ->
        :ok

      [pattern] ->
        {:error,
         {"the output path must name a single file, but it contains \"#{pattern}\", " <>
            "which FFmpeg or ImageMagick would replace: #{path}", 1}}
    end
  end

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

  @doc """
  Return whether FFmpeg takes the input path `path` as the pattern of a numbered image sequence.

  Such a path contains exactly one `%d` or `%03d`, and every other `%` in the path belongs to a `%%`. FFmpeg reads
  any other path, such as `my%20dog%20big.jpg`, as the name of a single file.
  """
  @spec sequence_pattern?(path :: binary()) :: boolean()
  def sequence_pattern?(path) do
    conversions = ~r/%\d*(.?)/s |> Regex.scan(path, capture: :all_but_first) |> List.flatten()
    Enum.reject(conversions, &(&1 == "%")) == ["d"]
  end
end
