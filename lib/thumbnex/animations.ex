defmodule Thumbnex.Animations do
  @moduledoc """
  Looks up the duration of media files.
  """

  alias Thumbnex.Gifs
  alias Thumbnex.TemporaryFile

  @doc """
  Return the duration of the file in seconds.

  Returns `{:ok, :no_duration}` for files without a duration, such as still images.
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
        case FFprobe.duration(ffprobe_format) do
          :no_duration ->
            {:ok, format_names} = FFprobe.format_names(ffprobe_format)

            if "gif" in format_names do
              {:ok, Gifs.duration(input_path)}
            else
              {:ok, :no_duration}
            end

          duration ->
            {:ok, duration}
        end

      res ->
        res
    end
  end
end
