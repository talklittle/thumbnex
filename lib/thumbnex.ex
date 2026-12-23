defmodule Thumbnex do
  @moduledoc """
  Create thumbnails from images and videos.
  """

  alias Thumbnex.Animations
  alias Thumbnex.ExtractFrame
  alias Thumbnex.Gifs
  alias Thumbnex.TemporaryFile

  @doc """
  Create a thumbnail image.

  The output path must name a single file.
  Image format is inferred from output path file extension.
  To override, pass the `:format` option.

  Return `:ok` if everything goes well or `{:error, error_output}`

  Options:

  * `:width` - Width of the thumbnail. Defaults to input width.
  * `:height` - Height of the thumbnail. Defaults to input height.
  * `:max_width` - Maximum width of the thumbnail.
  * `:max_height` - Maximum height of the thumbnail.
  * `:format` - Output format for the thumbnail. Defaults to `output_path` extension, or `"png"` if indeterminate.
  * `:time_offset` - Timestamp in seconds at which to take screenshot, for videos and GIFs.
    By default picks a time near the beginning, based on video duration.
  """
  @spec create_thumbnail(binary, binary, Keyword.t()) ::
          :ok | {:error, {binary(), exit_status :: non_neg_integer}} | FFprobe.error()
  def create_thumbnail(input_path, output_path, opts \\ []) do
    input_path = Path.expand(input_path)
    output_path = Path.expand(output_path)

    max_width = number_opt(opts, :max_width, 1_000_000_000_000)
    max_height = number_opt(opts, :max_height, 1_000_000_000_000)
    format = normalize_format(Keyword.get(opts, :format, image_format_from_path(output_path)))
    desired_width = number_opt(opts, :width, nil)
    desired_height = number_opt(opts, :height, nil)

    with :ok <- check_output_path(output_path),
         {:ok, duration} <- Animations.duration(input_path),
         {:ok, frame_time} <- {:ok, number_opt(opts, :time_offset, frame_time(duration))},
         {:ok, single_frame_path} <-
           ExtractFrame.single_frame(input_path, frame_time, output_ext: ".#{format}") do
      save_and_remove(single_frame_path, output_path, format, fn image ->
        image
        |> resize_if_different(desired_width, desired_height)
        |> Mogrify.resize_to_limit("#{max_width}x#{max_height}")
      end)
    else
      {:error, _reason} = error ->
        error
    end
  end

  @doc """
  Create an animated GIF preview.

  The output path must name a single file.

  Options:

  * `:width` - Width of the thumbnail. Defaults to input width.
  * `:height` - Height of the thumbnail. Defaults to input height.
  * `:max_width` - Maximum width of the thumbnail.
  * `:max_height` - Maximum height of the thumbnail.
  * `:frame_count` - Number of frames to output. Default 4.
  * `:fps` - Frames per second of output GIF. Default 1.
  * `:optimize` - Add mogrify options to reduce output size. Default true.
  """
  @spec animated_gif_thumbnail(binary, binary, Keyword.t()) ::
          :ok | {:error, {binary(), exit_status :: non_neg_integer}} | FFprobe.error()
  def animated_gif_thumbnail(input_path, output_path, opts \\ []) do
    input_path = Path.expand(input_path)
    output_path = Path.expand(output_path)

    max_width = number_opt(opts, :max_width, 1_000_000_000_000)
    max_height = number_opt(opts, :max_height, 1_000_000_000_000)
    desired_width = number_opt(opts, :width, nil)
    desired_height = number_opt(opts, :height, nil)
    frame_count = number_opt(opts, :frame_count, 4)
    fps = number_opt(opts, :fps, 1)
    optimize = Keyword.get(opts, :optimize, true)

    with :ok <- check_output_path(output_path),
         {:ok, multi_frame_path} <-
           ExtractFrame.multiple_frames(input_path, frame_count, fps, output_ext: ".gif") do
      save_and_remove(multi_frame_path, output_path, image_format_from_path(output_path, "gif"), fn image ->
        image
        |> resize_if_different(desired_width, desired_height)
        |> Mogrify.resize_to_limit("#{max_width}x#{max_height}")
        |> optimize_mogrify_image(optimize)
      end)
    end
  end

  # Reject only a pattern that every ImageMagick version replaces with a number, such as "%d" or "%03o"
  defp check_output_path(output_path) do
    # Replace each "%%" so that the "%d" in "100%%d.png" does not count as a pattern
    case Regex.run(~r/%(?:0\d*)?[dox]/, String.replace(output_path, "%%", "/")) do
      nil -> :ok
      [pattern] -> TemporaryFile.number_pattern_error(output_path, pattern)
    end
  end

  defp save_and_remove(frame_path, output_path, format, transform) do
    image =
      frame_path
      |> Mogrify.open()
      |> Mogrify.verbose()
      |> transform.()

    # Keep a "%" away from ImageMagick, because ImageMagick 7 would write "my%20dog.png" under another name
    if format == image_format_from_path(output_path) and not String.contains?(output_path, "%") do
      Mogrify.save(image, path: output_path)
      :ok
    else
      save_through_copy(image, output_path, format)
    end
  rescue
    error in MatchError ->
      case error.term do
        {output, status} when is_binary(output) and is_integer(status) -> {:error, {output, status}}
        _ -> reraise error, __STACKTRACE__
      end
  after
    File.rm(frame_path)
  end

  # Save to a temporary file with extension matching the desired format, and copy that file to the
  # output path, because ImageMagick determines the format from the file extension.
  defp save_through_copy(image, output_path, format) do
    # Use a new directory, because ImageMagick writes several numbered files if the format holds one image per file
    directory = TemporaryFile.path("")
    temporary_path = Path.join(directory, "thumbnail.#{format}")
    output_path |> Path.dirname() |> File.mkdir_p!()
    File.mkdir!(directory)

    try do
      Mogrify.save(image, path: temporary_path)

      # Unlike File.cp/2, File.copy/2 keeps the permissions of an existing output file
      case File.copy(temporary_path, output_path) do
        {:ok, _} -> :ok
        {:error, reason} -> {:error, {"could not write #{output_path}: #{:file.format_error(reason)}", 1}}
      end
    after
      File.rm_rf(directory)
    end
  end

  defp image_format_from_path(path, default \\ "png") do
    case Path.extname(path) do
      "" -> default
      # remove "."
      extname -> String.slice(extname, 1..-1//1)
    end
  end

  defp normalize_format(format) do
    if String.starts_with?(format, "."), do: String.slice(format, 1..-1//1), else: format
  end

  defp frame_time(:no_duration), do: 0
  defp frame_time(short) when short < 4, do: 0
  defp frame_time(medium) when medium < 10, do: 1
  defp frame_time(long), do: 0.1 * long

  defp resize_if_different(image, nil, nil), do: image

  defp resize_if_different(%{width: width, height: height} = image, desired_width, desired_height) do
    if width != desired_width or height != desired_height do
      image |> Mogrify.resize("#{desired_width}x#{desired_height}")
    else
      image
    end
  end

  defp optimize_mogrify_image(image, true = _optimize) do
    Gifs.optimize_mogrify_image(image)
  end

  defp optimize_mogrify_image(image, false = _optimize), do: image

  defp number_opt(opts, key, default) do
    value = Keyword.get(opts, key)
    if is_number(value), do: value, else: default
  end
end
