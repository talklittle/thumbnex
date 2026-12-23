defmodule Thumbnex.Animations do
  @moduledoc """
  Looks up the duration of media files.
  """

  alias Thumbnex.Gifs
  alias Thumbnex.TemporaryFile

  @doc """
  Return the duration of the file in seconds.

  Returns `{:ok, :no_duration}` for files without a duration, such as PNG and JPEG images.
  Errors are returned as `FFprobe` reports them, for example `{:error, :no_such_file}`
  if the file does not exist, and `{:error, :invalid_file}` if it is not a media file.
  """
  @spec duration(file_path :: binary()) :: {:ok, float() | :no_duration} | FFprobe.error()
  def duration(input_path) do
    TemporaryFile.with_literal_path(input_path, &probe_duration/1)
  end

  defp probe_duration(input_path) do
    FFprobe.format(input_path)
    |> case do
      {:ok, ffprobe_format} ->
        {:ok, format_names} = FFprobe.format_names(ffprobe_format)
        duration = FFprobe.duration(ffprobe_format)

        cond do
          still_image?(format_names, input_path) -> {:ok, :no_duration}
          duration == :no_duration and "gif" in format_names -> {:ok, Gifs.duration(input_path)}
          true -> {:ok, duration}
        end

      res ->
        res
    end
  end

  # A still image such as a JPEG has no duration, although ffprobe reads the image as a sequence of one frame and
  # reports 1/25 second
  defp still_image?(format_names, input_path) do
    "image2" in format_names and not TemporaryFile.sequence_pattern?(input_path) and
      File.regular?(TemporaryFile.local_path(input_path))
  end
end
