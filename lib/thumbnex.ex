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
  * `:optimize` - Add mogrify options to reduce the size of a GIF output file. Default true.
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
    format = image_format_from_path(output_path, "gif")
    gif? = Gifs.output_path?(output_path)
    resize? = Enum.any?([:width, :height, :max_width, :max_height], &is_number(opts[&1]))
    # Extract full frames for a resize or another format, because FFmpeg stores only the changed area of each later
    # frame by default, and ImageMagick would treat that area as a whole frame
    full_frames? = resize? or not gif?

    with :ok <- check_output_path(output_path),
         {:ok, multi_frame_path} <-
           ExtractFrame.multiple_frames(input_path, frame_count, fps, output_ext: ".gif", full_frames: full_frames?) do
      save_and_remove(multi_frame_path, output_path, format, fn image ->
        image =
          image
          |> resize_if_different(desired_width, desired_height)
          |> Mogrify.resize_to_limit("#{max_width}x#{max_height}")

        # Skip other formats, because the reduction crops each frame to the area that changed
        if gif?, do: reduce_gif_size(image, optimize, full_frames?), else: image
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
    # Use a new directory, so that the directory contains only the files that ImageMagick wrote
    directory = TemporaryFile.path("")
    # Replace "%", because ImageMagick would write "thumbnail.5%" under the name "thumbnail-0.5%"
    temporary_path = Path.join(directory, "thumbnail.#{String.replace(format, "%", "_")}")
    output_path |> Path.dirname() |> File.mkdir_p!()
    File.mkdir!(directory)

    try do
      Mogrify.save(image, path: temporary_path)

      with :ok <- check_written_files(directory, temporary_path, output_path) do
        Enum.reduce_while(files_to_copy(directory, temporary_path, output_path), :ok, fn {source, target}, :ok ->
          case copy(source, target) do
            :ok -> {:cont, :ok}
            error -> {:halt, error}
          end
        end)
      end
    after
      File.rm_rf(directory)
    end
  end

  # Reject a format such as HTML, because ImageMagick writes each image on the page to a separate file, and the page
  # contains the temporary path of that file
  defp check_written_files(directory, temporary_path, output_path) do
    extension = temporary_path |> Path.basename() |> full_extension()
    extensions = directory |> File.ls!() |> Enum.map(&full_extension/1) |> Enum.uniq() |> Enum.sort()

    if extensions in [[], [extension]] do
      :ok
    else
      {:error,
       {"could not write #{output_path}: ImageMagick writes #{extension} output as several files " <>
          "(#{Enum.join(extensions, ", ")}). Use an output path that contains no \"%\".", 1}}
    end
  end

  # Return ".jpg" for "thumbnail-0.jpg", and ".jpg.gz" for "thumbnail.jpg-0.gz"
  defp full_extension(name), do: String.replace(name, ~r/^[^.]*|-\d+(?=\.[^.]*$)/, "")

  # Return a list of {source, target} paths
  defp files_to_copy(directory, temporary_path, output_path) do
    case number_suffixes(directory, temporary_path) do
      # Return the missing file, so that copying fails if ImageMagick wrote nothing
      [] ->
        [{temporary_path, output_path}]

      # Drop the number of a single file, because ImageMagick 7 writes "thumbnail-0.gif" if the path of the temporary
      # directory contains "%"
      [suffix] ->
        [{insert_suffix(temporary_path, suffix), output_path}]

      # Keep the numbers, such as "my%20dog-0.jpg" for "thumbnail-0.jpg", because ImageMagick writes one file per
      # frame if the format holds one image per file
      suffixes ->
        for suffix <- suffixes, do: {insert_suffix(temporary_path, suffix), insert_suffix(output_path, suffix)}
    end
  end

  # Return a list such as ["-0", "-1"] for numbered files, with "" for a file without a number
  defp number_suffixes(directory, temporary_path) do
    # Keep "thumbnail.jpg" for "thumbnail.jpg.gz", because ImageMagick then writes "thumbnail.jpg-0.gz"
    root = temporary_path |> Path.basename() |> Path.rootname()

    for name <- File.ls!(directory),
        [suffix] <- [Regex.run(~r/^#{Regex.escape(root)}((?:-\d+)?)\./, name, capture: :all_but_first)],
        do: suffix
  end

  defp insert_suffix(path, suffix), do: Path.rootname(path) <> suffix <> Path.extname(path)

  defp copy(source, target) do
    # Unlike File.cp/2, File.copy/2 keeps the permissions of an existing output file
    case File.copy(source, target) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, {"could not write #{target}: #{:file.format_error(reason)}", 1}}
    end
  end

  defp image_format_from_path(path, default \\ "png") do
    # Require a file name before ".jpg.gz", because ImageMagick ignores the "jpg" of a hidden file such as "dir/.jpg.gz"
    case {Path.extname(path), Regex.run(~r/[^\/]\.(\w+\.(?:gz|z|bz2))\z/i, path)} do
      # Return "jpg.gz" for "out.jpg.gz", because ImageMagick takes the format from the "jpg"
      {_, [_, format]} -> format
      {"", nil} -> default
      # remove "."
      {extname, nil} -> String.slice(extname, 1..-1//1)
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

  defp reduce_gif_size(image, optimize, full_frames?) do
    cond do
      optimize ->
        Gifs.optimize_mogrify_image(image)

      # Reduce full frames even without :optimize, because these options are lossless and full frames can make the file
      # many times larger
      full_frames? ->
        image |> Mogrify.custom("layers", "OptimizeFrame") |> Mogrify.custom("layers", "OptimizeTransparency")

      true ->
        image
    end
  end

  defp number_opt(opts, key, default) do
    value = Keyword.get(opts, key)
    if is_number(value), do: value, else: default
  end
end
