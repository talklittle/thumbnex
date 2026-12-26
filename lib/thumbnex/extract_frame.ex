defmodule Thumbnex.ExtractFrame do
  @moduledoc """
  Extracts single frames or multi-frame GIFs from video and image files using FFmpeg.
  """

  alias Thumbnex.Animations
  alias Thumbnex.TemporaryFile

  import FFmpex
  use FFmpex.Options

  # The extensions in the IMG_TAGS table of FFmpeg's libavformat/img2.c
  @numbered_extensions ~w(.jpeg .jpg .jps .mpo .ljpg .jls .png .pns .mng .ppm .pnm .pgm .pgmyuv .pbm .pam .pfm
                          .phm .cri .pix .dds .mpg1-img .mpg2-img .mpg4-img .y .raw .bmp .tga .tiff .tif .dng
                          .sgi .ptx .pcd .pcx .pic .pct .pict .sun .ras .rs .im1 .im8 .im24 .im32 .sunras .svg
                          .svgz .j2c .jp2 .jpc .j2k .dpx .exr .yuv10 .webp .xbm .xpm .xface .xwd .img .ximg
                          .timg .vbn .jxl .qoi .hdr .wbmp)

  @doc """
  Extract a single frame from the input file.

  Specify the time offset in seconds (0 for still images).

  Returns a tuple with :ok and the path of the single frame image file or :error and cmd output and exit status

  Options:

  * `:output_path` - Where to store the resulting file. Must name a single file and must not be the input file.
    Defaults to temporary file.
  * `:output_ext` - File extension for output. Ignored if `:output_path` is set. Defaults to `".png"`.
  * `:overwrite` - Replace an existing file at `:output_path`, or the target of a symlink there, instead of
    returning an error. The old file may be lost even if the extraction fails. Defaults to `false`.
  """
  @spec single_frame(
          file_path :: binary(),
          time_offset_seconds :: number(),
          opts :: keyword()
        ) ::
          {:ok, binary()} | {:error, {binary(), exit_status :: non_neg_integer}}
  def single_frame(file_path, time_offset_seconds, opts \\ []) do
    with :ok <- check_single_frame_output(opts) do
      run(file_path, opts, ".png", fn command ->
        command
        |> add_file_option(option_ss(time_offset_seconds))
        |> add_file_option(option_vframes(1))
        # Make FFmpeg write to the exact output path, because FFmpeg 4.4 writes "my%20big.png" to a file named "my".
        # FFmpeg ignores this option for other formats, such as GIF.
        |> add_file_option(option_update(1))
      end)
    end
  end

  @doc """
  Extract multiple frames from the input file.
  Specify the number of frames, and the frames per second, to output.

  Returns a tuple with :ok and the path of the output file (a single file containing multiple frames) or :error and the cmd output and exit status

  Options:

  * `:output_path` - Where to store the resulting file. Must not be the input file. Defaults to temporary file.
    For a format with one image per frame, such as PNG, use a pattern such as `"frame-%d.png"`. FFmpeg numbers
    the files from 1 and replaces existing ones even if `:overwrite` is `false`. The returned path is the pattern.
  * `:output_ext` - File extension for output. Ignored if `:output_path` is set. Defaults to `".gif"`.
  * `:overwrite` - Replace an existing file at `:output_path`, or the target of a symlink there, instead of
    returning an error. The old file may be lost even if the extraction fails. Defaults to `false`.
  """
  @spec multiple_frames(
          file_path :: binary(),
          frame_count :: non_neg_integer(),
          fps :: non_neg_integer(),
          opts :: keyword()
        ) ::
          {:ok, binary()} | {:error, {binary(), exit_status :: non_neg_integer}} | FFprobe.error()
  def multiple_frames(file_path, frame_count, fps, opts \\ []) when is_number(frame_count) and is_number(fps) do
    Animations.duration(file_path)
    |> case do
      {:ok, original_duration} ->
        run(file_path, opts, ".gif", fn command ->
          command
          |> add_file_option(option_vframes(frame_count))
          |> add_frame_spacing(original_duration, frame_count, fps)
          |> add_full_frames(Keyword.get(opts, :full_frames, false))
        end)

      res ->
        res
    end
  end

  # Reject only a path that FFmpeg would number, because FFmpeg writes a path such as "my%20dog.gif" literally
  defp check_single_frame_output(opts) do
    with {:ok, output_path} <- Keyword.fetch(opts, :output_path),
         true <- numbered_output?(output_path) do
      [pattern] = Regex.run(~r/%\d*d/, output_path)
      TemporaryFile.number_pattern_error(output_path, pattern)
    else
      _ -> :ok
    end
  end

  defp run(file_path, opts, default_ext, add_options) do
    overwrite? = Keyword.get(opts, :overwrite, false)

    case Keyword.fetch(opts, :output_path) do
      {:ok, output_path} ->
        extract(file_path, output_path, overwrite?, add_options)

      :error ->
        temporary_path = opts |> Keyword.get(:output_ext, default_ext) |> TemporaryFile.path()

        with {:error, _} = error <- extract(file_path, temporary_path, overwrite?, add_options) do
          TemporaryFile.remove_all(temporary_path)
          error
        end
    end
  end

  defp extract(file_path, output_path, overwrite?, add_options) do
    local_output = TemporaryFile.local_path(output_path)

    # Use the directory of local_output, so that the temporary file can be renamed there, and the extension of
    # output_path, so that FFmpeg picks the format that the caller named
    temporary_path = TemporaryFile.path(extension(output_path), Path.dirname(local_output))

    # Check for the input file and for an existing file here, because FFmpeg skips both of its own checks for some
    # image files
    cond do
      same_file?(TemporaryFile.local_path(file_path), local_output) ->
        {:error, {"the output path is the input file: #{output_path}", 1}}

      # Ignore a file whose name is the pattern itself, such as "frame-%d.png", because FFmpeg never writes to that file
      not overwrite? and not numbered_output?(output_path) and match?({:ok, _}, File.lstat(local_output)) ->
        already_exists_error(output_path)

      # Write in place when FFmpeg would number temporary_path, as for "dir-%d/my%20big.png", where only the
      # "%20b" in the file name stops FFmpeg from numbering the output path
      new_file?(output_path, local_output) and not numbered_output?(temporary_path) ->
        extract_to_new_file(file_path, output_path, local_output, temporary_path, overwrite?, add_options)

      true ->
        extract_in_place(file_path, output_path, local_output, overwrite?, add_options)
    end
  end

  # Exclude a URL and a numbered output such as "frame-%d.png", because FFmpeg chooses which files to write for them.
  # Exclude a playlist such as "out.m3u8" and a raw image such as "out.Y", because FFmpeg names the segment files after
  # the playlist, and the files "out.U" and "out.V" after "out.Y".
  defp new_file?(output_path, local_output) do
    not url?(output_path) and not numbered_output?(output_path) and not playlist?(output_path) and
      not planar?(output_path) and missing?(local_output)
  end

  defp missing?(path), do: File.lstat(path) == {:error, :enoent}

  defp playlist?(output_path), do: String.downcase(extension(output_path)) == ".m3u8"

  defp planar?(output_path), do: String.downcase(extension(output_path)) == ".y"

  # FFmpeg numbers files only if the extension is in @numbered_extensions and every "%" in the path belongs to a
  # "%d", "%03d" or "%%". For ".webp", also require that the path has only one number pattern, because FFmpeg writes a
  # path such as "my%20dog%20days.webp" literally.
  defp numbered_output?(output_path) do
    conversions = ~r/%\d*(.?)/s |> Regex.scan(output_path, capture: :all_but_first) |> List.flatten()
    ext = String.downcase(extension(output_path))

    "d" in conversions and Enum.all?(conversions, &(&1 in ["d", "%"])) and ext in @numbered_extensions and
      (ext != ".webp" or TemporaryFile.sequence_pattern?(output_path))
  end

  # Require two characters before the colon, so that a Windows drive such as "C:" is not a URL
  defp url?("file:" <> _), do: false
  defp url?(path), do: path =~ ~r/^[a-z][a-z0-9+.-]+:/i

  defp already_exists_error(output_path) do
    {:error, {"the output path already exists: #{output_path} (pass overwrite: true to replace it)", 1}}
  end

  defp extract_in_place(file_path, output_path, local_output, overwrite?, add_options) do
    new? = missing?(local_output)

    case execute_command(file_path, in_place_path(output_path), overwrite?, add_options) do
      {:ok, _} ->
        {:ok, output_path}

      error ->
        # Delete only the file at the output path, because a file with a name that FFmpeg derives from that path, such
        # as a playlist segment, may have existed before the call
        if new?, do: File.rm(local_output)
        error
    end
  end

  # Prefix "file:" so that FFmpeg reads "a:b.png" as a file name, not as a path for the protocol "a". Leave a playlist
  # path unchanged, because FFmpeg would copy the prefix into the segment names that the playlist lists.
  defp in_place_path(output_path) do
    if url?(output_path) or playlist?(output_path),
      do: output_path,
      else: "file:" <> TemporaryFile.local_path(output_path)
  end

  # FFmpeg writes a temporary file, which is renamed to the output path only after FFmpeg has succeeded
  defp extract_to_new_file(file_path, output_path, local_output, temporary_path, overwrite?, add_options) do
    try do
      # Prefix "file:" so that FFmpeg reads a colon in a directory name as part of the path, not as the end of a
      # protocol name
      with {:ok, _} <- execute_command(file_path, "file:" <> temporary_path, false, add_options) do
        case move(temporary_path, local_output, overwrite?) do
          :ok -> {:ok, output_path}
          {:error, :eexist} -> already_exists_error(output_path)
          {:error, reason} -> {:error, {"could not write #{output_path}: #{:file.format_error(reason)}", 1}}
        end
      end
    after
      File.rm(temporary_path)
    end
  end

  # Prepend "x" because Path.extname/1 returns "" for a name such as ".gif", from which FFmpeg takes the format
  defp extension(output_path) do
    name = output_path |> TemporaryFile.local_path() |> Path.basename()
    Path.extname("x" <> name)
  end

  defp move(temporary_path, path, true = _overwrite?), do: File.rename(temporary_path, path)

  # Create `path` exclusively before the rename, because a rename alone would replace a file that another call
  # wrote to `path`
  defp move(temporary_path, path, false = _overwrite?) do
    with :ok <- File.write(path, "", [:exclusive]) do
      case File.rename(temporary_path, path) do
        :ok ->
          :ok

        error ->
          File.rm(path)
          error
      end
    end
  end

  # Also true when one path is a symlink or hard link to the file at the other path
  defp same_file?(path, other_path) do
    case {File.stat(path), File.stat(other_path)} do
      {{:ok, %File.Stat{inode: inode} = stat}, {:ok, other_stat}} when inode != 0 ->
        {stat.major_device, inode} == {other_stat.major_device, other_stat.inode}

      {{:ok, _}, {:error, _}} ->
        false

      {{:error, _}, {:ok, _}} ->
        false

      # Compare the paths as text only when neither file exists, as for the pattern "frame-%d.png", or when the inode
      # is 0, as for every file on Windows, because Path.expand/1 resolves ".." after a symlink to the wrong directory
      _ ->
        Path.expand(path) == Path.expand(other_path)
    end
  end

  defp execute_command(file_path, output_path, overwrite?, add_options) do
    TemporaryFile.with_literal_path(file_path, fn input_path ->
      new_command()
      |> add_overwrite(overwrite?)
      |> add_global_option(option_abort_on("empty_output"))
      |> add_input_file(input_path)
      |> add_output_file(output_path)
      |> add_options.()
      |> execute()
    end)
  end

  defp add_overwrite(command, true = _overwrite?), do: add_global_option(command, option_y())
  defp add_overwrite(command, false = _overwrite?), do: command

  # Guard against still image (no duration) and frame count 0 (divide by zero)
  defp add_frame_spacing(command, duration, frame_count, fps)
       when is_number(duration) and duration > 0 and frame_count != 0 do
    # use setpts filter to prevent output FPS from influencing which input frames are chosen
    secs_per_frame = duration / frame_count
    add_file_option(command, option_vf("setpts=PTS/#{secs_per_frame}/#{fps},fps=#{fps}"))
  end

  defp add_frame_spacing(command, _no_duration, _frame_count, _fps), do: command

  # Handle :full_frames, an internal option for GIF output. It makes FFmpeg store every frame in full, instead of only
  # the area that changed.
  defp add_full_frames(command, true = _full_frames?) do
    option = %FFmpex.Option{name: "-gifflags", require_arg: true, argument: "-offsetting-transdiff"}
    add_file_option(command, option)
  end

  defp add_full_frames(command, false = _full_frames?), do: command
end
