defmodule ThumbnexTest do
  use ExUnit.Case
  doctest Thumbnex

  @fixture_video Path.join(__DIR__, "fixtures/cat_fade_in.mp4")
  @fixture_image Path.join(__DIR__, "fixtures/cat.jpg")
  @fixture_gif Path.join(__DIR__, "fixtures/cat_2frame.gif")
  @fixture_invalid_video Path.join(__DIR__, "fixtures/cat_invalid_video.mp4")
  @output_file Path.join(System.tmp_dir(), "thumbnex-test-output.jpg")
  @output_gif Path.join(System.tmp_dir(), "thumbnex-test-output.gif")

  test "black image is smaller than cat image" do
    :ok = Thumbnex.create_thumbnail(@fixture_video, @output_file, time_offset: 0)
    %{size: black_size} = File.stat!(@output_file)

    :ok = Thumbnex.create_thumbnail(@fixture_video, @output_file, time_offset: 3)
    %{size: cat_size} = File.stat!(@output_file)

    assert black_size < cat_size
  end

  test "thumbnail of still image retains same dimensions" do
    %{width: width, height: height} = @fixture_image |> Mogrify.open() |> Mogrify.verbose()
    :ok = Thumbnex.create_thumbnail(@fixture_image, @output_file)
    assert %{width: ^width, height: ^height} = @output_file |> Mogrify.open() |> Mogrify.verbose()
  end

  test "max_width and max_height" do
    :ok = Thumbnex.create_thumbnail(@fixture_video, @output_file, max_width: 160, max_height: 160)

    assert %{width: 160, height: 120} = @output_file |> Mogrify.open() |> Mogrify.verbose()
  end

  test "preserve aspect when only one dimension specified, for still image" do
    :ok = Thumbnex.create_thumbnail(@fixture_image, @output_file, width: 150)
    assert %{width: 150, height: 100} = @output_file |> Mogrify.open() |> Mogrify.verbose()

    :ok = Thumbnex.create_thumbnail(@fixture_image, @output_file, height: 100)
    assert %{width: 150, height: 100} = @output_file |> Mogrify.open() |> Mogrify.verbose()
  end

  test "animated gif duration" do
    assert 1.0 == Thumbnex.Gifs.duration(@fixture_gif)
  end

  test "animated gif duration when the path contains a space" do
    gif_path = Path.join(System.tmp_dir(), "thumbnex test input.gif")
    on_exit(fn -> File.rm(gif_path) end)
    File.cp!(@fixture_gif, gif_path)

    assert 1.0 == Thumbnex.Gifs.duration(gif_path)
  end

  for {sign, word} <- [{"-", "dash"}, {"+", "plus"}] do
    test "animated gif duration when the path starts with a #{word}" do
      in_temporary_dir(fn ->
        gif_path = unquote(sign) <> "negate"
        File.cp!(@fixture_gif, gif_path)

        assert 1.0 == Thumbnex.Gifs.duration(gif_path)
      end)
    end

    test "animated gif duration does not read a path that starts with a #{word} as an option" do
      in_temporary_dir(fn ->
        assert_raise MatchError, fn -> Thumbnex.Gifs.duration(unquote(sign) <> "negate") end
      end)
    end
  end

  test "animated_gif_thumbnail/3 creates a GIF with 4 frames" do
    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif)
    assert %{frame_count: 4} = @output_gif |> Mogrify.open() |> Mogrify.verbose()
  end

  test "animated_gif_thumbnail/3 with frame_count: 10" do
    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif, frame_count: 10)
    assert %{frame_count: 10} = @output_gif |> Mogrify.open() |> Mogrify.verbose()
  end

  test "animated_gif_thumbnail/3 with higher frame_count has higher duration, with fixed FPS" do
    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif, frame_count: 5)
    duration_1 = Thumbnex.Gifs.duration(@output_gif)

    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif, frame_count: 10)
    duration_2 = Thumbnex.Gifs.duration(@output_gif)

    assert duration_1 == 0.5 * duration_2
  end

  test "animated_gif_thumbnail/3 with higher FPS is shorter duration" do
    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif, fps: 1)
    duration_1 = Thumbnex.Gifs.duration(@output_gif)

    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif, fps: 2)
    duration_2 = Thumbnex.Gifs.duration(@output_gif)

    assert duration_1 == 2 * duration_2
  end

  test "animated_gif_thumbnail/3 FPS and frame_count cancel each other's effect on output duration" do
    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif, fps: 2, frame_count: 5)

    duration_1 = Thumbnex.Gifs.duration(@output_gif)

    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif, fps: 4, frame_count: 10)

    duration_2 = Thumbnex.Gifs.duration(@output_gif)

    assert duration_1 == duration_2
  end

  test "animated_gif_thumbnail/3 of an image without a duration creates a single-frame GIF" do
    png_path = Path.join(System.tmp_dir(), "thumbnex-test-input.png")
    on_exit(fn -> File.rm(png_path) end)
    @fixture_image |> Mogrify.open() |> Mogrify.format("png") |> Mogrify.save(path: png_path)
    assert {:ok, :no_duration} = Thumbnex.Animations.duration(png_path)

    :ok = Thumbnex.animated_gif_thumbnail(png_path, @output_gif)
    assert %{frame_count: 1} = @output_gif |> Mogrify.open() |> Mogrify.verbose()
  end

  test "animated_gif_thumbnail/3 of a JPEG creates a single-frame GIF" do
    :ok = Thumbnex.animated_gif_thumbnail(@fixture_image, @output_gif)
    assert %{frame_count: 1} = @output_gif |> Mogrify.open() |> Mogrify.verbose()
  end

  test "optimized GIF has smaller filesize than unoptimized" do
    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif, optimize: true)
    %{size: optimized} = File.stat!(@output_gif)

    :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, @output_gif, optimize: false)
    %{size: unoptimized} = File.stat!(@output_gif)

    assert optimized < unoptimized
  end

  for opts <- [
        [width: 160, height: 120],
        [width: 160, height: 120, optimize: false],
        [max_width: 160, max_height: 120],
        [max_width: 160, max_height: 120, optimize: false]
      ] do
    test "animated_gif_thumbnail/3 keeps the motion of the video with #{inspect(opts)}" do
      in_temporary_dir(fn ->
        write_moving_box_video("box.mkv")

        assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", "full.gif", optimize: false)
        assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", "half.gif", unquote(opts))

        full = box_edges("full.gif", 320, 240)
        half = box_edges("half.gif", 160, 120)

        assert length(Enum.uniq(full)) == 4
        assert length(half) == 4

        for {full_edges, half_edges} <- Enum.zip(full, half),
            {full_edge, half_edge} <- Enum.zip(full_edges, half_edges) do
          assert_in_delta half_edge, full_edge / 2, 2
        end
      end)
    end
  end

  for path <- ["out.jpg", "my%20dog.png", "out.tiff", "out.tif", "out.pm", "out.gif87", "out.jpg.gz"],
      optimize <- [true, false] do
    test "animated_gif_thumbnail/3 writes full frames to #{path} with optimize: #{optimize}" do
      in_temporary_dir(fn ->
        write_moving_box_video("box.mkv")

        assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", unquote(path), optimize: unquote(optimize))

        sizes =
          for file <- File.ls!() -- ["box.mkv"] do
            # Rename the file, because ImageMagick would replace a "%" in the path
            File.rename!(file, "frame" <> Path.extname(file))
            {sizes, 0} = System.cmd("identify", ["-format", "%wx%h\\n", "frame" <> Path.extname(file)])
            String.split(sizes)
          end

        assert List.flatten(sizes) == List.duplicate("320x240", 4)
      end)
    end
  end

  test "animated_gif_thumbnail/3 writes full frames if ImageMagick cannot list its formats" do
    replace_convert(~S([ "$1" = -list ] && exit 1; exec "$convert" "$@"))

    in_temporary_dir(fn ->
      write_moving_box_video("box.mkv")

      assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", "out.png")
      assert {sizes, 0} = System.cmd("identify", ["-format", "%wx%h\\n" | Path.wildcard("out-*.png")])
      assert String.split(sizes) == List.duplicate("320x240", 4)
    end)
  end

  test "animated_gif_thumbnail/3 writes full frames if ImageMagick lists its formats without a module column" do
    replace_convert(~S"""
    [ "$1" = -list ] || exec "$convert" "$@"
    "$convert" "$@" | sed -E 's/^( *[^ ]+ +)[^ ]+ +([r-][w-][+-] )/\1\2/'
    """)

    in_temporary_dir(fn ->
      write_moving_box_video("box.mkv")

      assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", "out.png")
      assert {sizes, 0} = System.cmd("identify", ["-format", "%wx%h\\n" | Path.wildcard("out-*.png")])
      assert String.split(sizes) == List.duplicate("320x240", 4)
    end)
  end

  test "animated_gif_thumbnail/3 optimizes a GIF with an uppercase extension" do
    in_temporary_dir(fn ->
      assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, "lower.gif")
      assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, "upper.GIF")
      assert File.stat!("upper.GIF").size == File.stat!("lower.gif").size
    end)
  end

  for path <- ["thumb.gif.tmp", "sale 2.5%"] do
    test "animated_gif_thumbnail/3 optimizes #{path}, which ImageMagick writes as a GIF" do
      in_temporary_dir(fn ->
        assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, "thumb.gif")
        assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, unquote(path))
        assert File.stat!(unquote(path)).size == File.stat!("thumb.gif").size
      end)
    end
  end

  for path <- ["out.gif.gz", "out.GIF.GZ", "out.gif.Z", "out.gif.bz2", "out.gz", "out.gif.tmp.gz", "my%20dog.gif.gz"] do
    test "animated_gif_thumbnail/3 optimizes #{path}, which ImageMagick writes as a compressed GIF" do
      in_temporary_dir(fn ->
        write_moving_box_video("box.mkv")

        assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", "plain.gif")
        assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", unquote(path))

        # Rename the file, because ImageMagick would replace a "%" in the path
        File.rename!(unquote(path), "compressed" <> Path.extname(unquote(path)))

        [plain, compressed] =
          for file <- ["plain.gif", "compressed" <> Path.extname(unquote(path))] do
            assert {frames, 0} = System.cmd("identify", ["-format", "%m %wx%h%O\\n", file])
            String.split(frames, "\n", trim: true)
          end

        assert ["GIF 320x240+0+0" | _] = plain
        assert compressed == plain
      end)
    end
  end

  for opts <- [[], [width: 160, height: 120], [max_width: 160]] do
    test "animated_gif_thumbnail/3 stores only the changed area with optimize: false and #{inspect(opts)}" do
      in_temporary_dir(fn ->
        write_moving_box_video("box.mkv", "color=gray:s=320x240:d=4:r=10,noise=alls=100")

        assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", "out.gif", [optimize: false] ++ unquote(opts))

        assert {"", 0} = System.cmd("convert", ["out.gif", "-coalesce", "full.gif"], stderr_to_stdout: true)
        assert File.stat!("out.gif").size < File.stat!("full.gif").size / 2
      end)
    end
  end

  for opts <- [[max_width: 320], [width: 320, height: 240]] do
    test "animated_gif_thumbnail/3 keeps the file small with optimize: false and #{inspect(opts)}, the video's own size" do
      in_temporary_dir(fn ->
        # Move a box along the top and the bottom edge, so that the changed area covers most of each frame
        write_moving_box_video(
          "box.mkv",
          "color=gray:s=320x240:d=4:r=10,noise=c0s=30[noise];color=blue:s=40x40:d=4:r=10,split[top][bottom];" <>
            "[noise][top]overlay=x=t*60:y=0[with_top];[with_top][bottom]overlay=x=280-t*60:y=200"
        )

        assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", "plain.gif", optimize: false)
        assert :ok = Thumbnex.animated_gif_thumbnail("box.mkv", "sized.gif", [optimize: false] ++ unquote(opts))

        assert File.stat!("sized.gif").size < File.stat!("plain.gif").size * 1.5

        [plain, sized] =
          for file <- ["plain.gif", "sized.gif"] do
            assert {pixels, 0} = System.cmd("convert", [file, "-coalesce", "-depth", "8", "rgb:-"])
            pixels
          end

        assert byte_size(plain) == 4 * 320 * 240 * 3
        assert sized == plain
      end)
    end
  end

  test "invalid video" do
    assert {:error, _reason} =
             Thumbnex.create_thumbnail(@fixture_invalid_video, @output_file, time_offset: 0)
  end

  describe "Thumbnex.Animations.duration/1" do
    test "returns a duration for a gif" do
      assert {:ok, 1.0} == Thumbnex.Animations.duration(@fixture_gif)
    end

    test "returns :no_duration for a JPEG" do
      assert {:ok, :no_duration} == Thumbnex.Animations.duration(@fixture_image)
    end

    test "returns :no_duration for a JPEG given as a \"file:\" path" do
      assert {:ok, :no_duration} == Thumbnex.Animations.duration("file:" <> @fixture_image)
    end

    for name <- ["cat-%d.jpg", "my%20dog%20big.jpg", "my%20dog%20den.jpg", "100%%d.jpg"] do
      test "returns :no_duration for a JPEG named #{name}" do
        in_temporary_dir(fn ->
          File.cp!(@fixture_image, unquote(name))

          assert {:ok, :no_duration} == Thumbnex.Animations.duration(unquote(name))
        end)
      end
    end

    test "returns a duration for an image sequence" do
      in_temporary_dir(fn ->
        for n <- 0..2, do: write_png("frame-#{n}.png")

        assert {:ok, 0.12} == Thumbnex.Animations.duration("frame-%d.png")
      end)
    end

    test "returns a duration for an image sequence when a file has the pattern as its name" do
      in_temporary_dir(fn ->
        for n <- 0..2, do: write_png("frame-#{n}.png")
        # Copy the file, because Mogrify would expand the name "frame-%d.png" and write "frame-0.png"
        File.cp!("frame-0.png", "frame-%d.png")

        assert {:ok, 0.12} == Thumbnex.Animations.duration("frame-%d.png")
      end)
    end

    test "probes a path that starts with a dash as a file" do
      in_temporary_dir(fn ->
        File.cp!(@fixture_video, "-dash.mp4")

        assert Thumbnex.Animations.duration("-dash.mp4") == Thumbnex.Animations.duration(@fixture_video)
      end)
    end

    test "does not read a path that starts with a dash as an ffprobe option" do
      in_temporary_dir(fn ->
        assert {:error, :no_such_file} == Thumbnex.Animations.duration("-version")
        assert {:error, :no_such_file} == Thumbnex.Animations.duration("-report")
        assert File.ls!() == []
      end)
    end
  end

  describe "Thumbnex.ExtractFrame.single_frame/3" do
    test "returns error for invalid video" do
      assert {:error, _res} =
               Thumbnex.ExtractFrame.single_frame(@fixture_invalid_video, 0,
                 output_ext: ".jpg",
                 output_path: @output_file
               )
    end

    test "names temporary files independently of the :rand seed" do
      paths =
        for _ <- 1..2 do
          :rand.seed(:exsss, {1, 2, 3})
          assert {:ok, path} = Thumbnex.ExtractFrame.single_frame(@fixture_image, 0, output_ext: ".jpg")
          on_exit(fn -> File.rm(path) end)
          path
        end

      assert length(Enum.uniq(paths)) == 2
    end

    test "writes to an output path that starts with a dash" do
      in_temporary_dir(fn ->
        assert {:ok, "-out.jpg"} = Thumbnex.ExtractFrame.single_frame(@fixture_video, 0, output_path: "-out.jpg")
        assert File.ls!() == ["-out.jpg"]
      end)
    end
  end

  describe "an output path that already exists" do
    for path <- ["out.png", "out.gif"] do
      test "is kept by single_frame/3 for #{path}" do
        in_temporary_dir(fn ->
          path = unquote(path)
          File.write!(path, "old")

          assert {:error, {message, 1}} = Thumbnex.ExtractFrame.single_frame(@fixture_video, 3, output_path: path)
          assert message =~ "already exists"
          assert File.ls!() == [path]
          assert File.read!(path) == "old"
        end)
      end
    end

    for path <- ["out.png", "out.gif"] do
      test "is overwritten by single_frame/3 with overwrite: true for #{path}" do
        in_temporary_dir(fn ->
          path = unquote(path)
          File.write!(path, "old")

          assert {:ok, ^path} =
                   Thumbnex.ExtractFrame.single_frame(@fixture_video, 3, output_path: path, overwrite: true)

          assert File.ls!() == [path]
          assert File.read!(path) != "old"
        end)
      end
    end

    test "is kept by multiple_frames/4" do
      in_temporary_dir(fn ->
        File.write!("out.gif", "old")

        assert {:error, {message, 1}} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "out.gif")

        assert message =~ "already exists"
        assert File.read!("out.gif") == "old"
      end)
    end

    test "is kept by multiple_frames/4 for a .webp path with two number patterns" do
      in_temporary_dir(fn ->
        path = "my%20dog%20days.webp"
        File.write!(path, "old")

        assert {:error, {message, 1}} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 3, 1, output_path: path)

        assert message =~ "already exists"
        assert File.ls!() == [path]
        assert File.read!(path) == "old"
      end)
    end

    test "is left intact by multiple_frames/4 when its name is the number pattern itself" do
      in_temporary_dir(fn ->
        File.write!("frame-%d.png", "old")

        assert {:ok, "frame-%d.png"} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 3, 1, output_path: "frame-%d.png")

        assert Enum.sort(File.ls!()) == ["frame-%d.png", "frame-1.png", "frame-2.png", "frame-3.png"]
        assert File.read!("frame-%d.png") == "old"
      end)
    end

    test "is overwritten by multiple_frames/4 with overwrite: true" do
      in_temporary_dir(fn ->
        File.write!("out.gif", "old")
        opts = [output_path: "out.gif", overwrite: true]

        assert {:ok, "out.gif"} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, opts)
        assert %{format: "gif", frame_count: 4} = "out.gif" |> Mogrify.open() |> Mogrify.verbose()
      end)
    end

    for path <- ["a:b.png", "12:30.png"] do
      test "is overwritten by single_frame/3 with overwrite: true for #{path}, which has a colon" do
        in_temporary_dir(fn ->
          path = unquote(path)
          File.write!(path, "old")
          opts = [output_path: path, overwrite: true]

          assert {:ok, ^path} = Thumbnex.ExtractFrame.single_frame(@fixture_video, 3, opts)
          assert File.ls!() == [path]
          assert image_format(path) == "png"
        end)
      end
    end

    test "is kept when the output path is a file URL" do
      in_temporary_dir(fn ->
        File.write!("out.gif", "old")

        assert {:error, {message, 1}} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "file:out.gif")

        assert message =~ "already exists"
        assert File.ls!() == ["out.gif"]
        assert File.read!("out.gif") == "old"
      end)
    end

    test "is overwritten with overwrite: true when the output path is a file URL" do
      in_temporary_dir(fn ->
        File.write!("out.gif", "old")
        opts = [output_path: "file:out.gif", overwrite: true]

        assert {:ok, "file:out.gif"} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, opts)
        assert File.ls!() == ["out.gif"]
        assert %{format: "gif", frame_count: 4} = "out.gif" |> Mogrify.open() |> Mogrify.verbose()
      end)
    end

    for {path, file} <- [{"file:new.gif", "new.gif"}, {"file:a:b.gif", "a:b.gif"}] do
      test "is created by multiple_frames/4 for #{path}" do
        in_temporary_dir(fn ->
          path = unquote(path)
          file = unquote(file)

          assert {:ok, ^path} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: path)
          assert File.ls!() == [file]
          assert %{format: "gif", frame_count: 4} = ("./" <> file) |> Mogrify.open() |> Mogrify.verbose()
        end)
      end
    end

    for {input, output} <- [{"in.mp4", "file:in.mp4"}, {"file:in.mp4", "in.mp4"}],
        overwrite <- [false, true] do
      test "is left intact when #{output} is the output path for the input #{input}, with overwrite: #{overwrite}" do
        in_temporary_dir(fn ->
          File.cp!(@fixture_video, "in.mp4")
          input = unquote(input)
          opts = [output_path: unquote(output), overwrite: unquote(overwrite)]

          assert {:error, {single_message, 1}} = Thumbnex.ExtractFrame.single_frame(input, 0, opts)
          assert single_message =~ "is the input file"
          assert {:error, {multiple_message, 1}} = Thumbnex.ExtractFrame.multiple_frames(input, 2, 1, opts)
          assert multiple_message =~ "is the input file"
          assert File.read!("in.mp4") == File.read!(@fixture_video)
        end)
      end
    end

    test "is kept when it is a symlink without a target" do
      in_temporary_dir(fn ->
        File.ln_s!("target.gif", "link.gif")

        assert {:error, {message, 1}} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "link.gif")

        assert message =~ "already exists"
        assert File.ls!() == ["link.gif"]
        assert File.read_link!("link.gif") == "target.gif"
      end)
    end

    test "gives its extension, not the extension of its symlink target, to the output format" do
      in_temporary_dir(fn ->
        File.ln_s!("blob.bin", "link.gif")
        opts = [output_path: "link.gif", overwrite: true]

        assert {:ok, "link.gif"} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, opts)

        assert File.read_link!("link.gif") == "blob.bin"
        assert %{format: "gif", frame_count: 4} = "blob.bin" |> Mogrify.open() |> Mogrify.verbose()
      end)
    end

    test "is created by multiple_frames/4 for a name that is only an extension" do
      in_temporary_dir(fn ->
        assert {:ok, ".gif"} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: ".gif")
        assert File.ls!() == [".gif"]
        assert %{format: "gif", frame_count: 4} = "./.gif" |> Mogrify.open() |> Mogrify.verbose()
      end)
    end

    test "is written through with overwrite: true when it is a symlink without a target" do
      in_temporary_dir(fn ->
        File.ln_s!("target.gif", "link.gif")
        opts = [output_path: "link.gif", overwrite: true]

        assert {:ok, "link.gif"} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, opts)
        assert File.read_link!("link.gif") == "target.gif"
        assert %{format: "gif", frame_count: 4} = "target.gif" |> Mogrify.open() |> Mogrify.verbose()
      end)
    end

    for overwrite <- [false, true] do
      test "is kept when it is a cycle of symlinks, with overwrite: #{overwrite}" do
        in_temporary_dir(fn ->
          File.ln_s!("b.gif", "a.gif")
          File.ln_s!("a.gif", "b.gif")
          opts = [output_path: "a.gif", overwrite: unquote(overwrite)]

          assert {:error, {_, _}} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, opts)
          assert Enum.sort(File.ls!()) == ["a.gif", "b.gif"]
          assert File.read_link!("a.gif") == "b.gif"
          assert File.read_link!("b.gif") == "a.gif"
        end)
      end
    end

    test "is kept when another call is writing to it" do
      in_temporary_dir(fn ->
        extract = fn _ -> Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "out.gif") end
        results = 1..4 |> Task.async_stream(extract, max_concurrency: 4) |> Enum.map(fn {:ok, result} -> result end)

        assert {[{:ok, "out.gif"}], errors} = Enum.split_with(results, &match?({:ok, _}, &1))
        assert Enum.all?(errors, fn {:error, {message, 1}} -> message =~ "already exists" end)
        assert %{format: "gif", frame_count: 4} = "out.gif" |> Mogrify.open() |> Mogrify.verbose()
      end)
    end

    test "is overwritten by multiple_frames/4 for a numbered file" do
      in_temporary_dir(fn ->
        File.write!("frame-1.png", "old")

        assert {:ok, "frame-%d.png"} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 3, 1, output_path: "frame-%d.png")

        assert image_format("frame-1.png") == "png"
      end)
    end

    test "is not numbered by multiple_frames/4 for a GIF with %d in its name" do
      in_temporary_dir(fn ->
        assert {:ok, "clip-%d.gif"} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "clip-%d.gif")

        assert File.ls!() == ["clip-%d.gif"]
        assert "GIF89a" <> _ = File.read!("clip-%d.gif")
      end)
    end

    test "gives its name to the segment that FFmpeg writes beside a playlist" do
      in_temporary_dir(fn ->
        assert {:ok, "out.m3u8"} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "out.m3u8")

        files = File.ls!()
        assert "out0.ts" in files
        assert Enum.reject(files, &String.starts_with?(&1, "out")) == []

        playlist = File.read!("out.m3u8")
        assert playlist =~ "out0.ts"
        refute playlist =~ "file:"
      end)
    end

    for overwrite <- [false, true] do
      test "gives no prefix to the segments of a playlist named \".m3u8\", with overwrite: #{overwrite}" do
        in_temporary_dir(fn ->
          if unquote(overwrite), do: File.write!(".m3u8", "old")
          opts = [output_path: ".m3u8", overwrite: unquote(overwrite)]

          assert {:ok, ".m3u8"} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, opts)
          assert Enum.sort(File.ls!()) == [".m3u8", "0.ts", "1.ts"]

          segments = ".m3u8" |> File.read!() |> String.split("\n", trim: true) |> Enum.reject(&(&1 =~ ~r/^#/))
          assert segments == ["0.ts", "1.ts"]
        end)
      end
    end

    for path <- ["out.Y", "out.y"] do
      test "gives its name to the U and V planes that FFmpeg writes beside #{path}" do
        in_temporary_dir(fn ->
          path = unquote(path)

          assert {:ok, ^path} = Thumbnex.ExtractFrame.single_frame(@fixture_video, 0, output_path: path)
          assert Enum.sort(File.ls!()) == Enum.sort([path, "out.U", "out.V"])
        end)
      end
    end

    test "writes a DASH manifest and its segments under their own names" do
      in_temporary_dir(fn ->
        assert {:ok, "out.mpd"} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "out.mpd")

        files = File.ls!()
        assert "out.mpd" in files
        assert "init-stream0.m4s" in files
        refute Enum.any?(files, &String.starts_with?(&1, "thumbnex-"))
      end)
    end

    for {fixture, input} <- [{"cat_2frame.gif", "in.gif"}, {"cat.jpg", "in.jpg"}, {"cat_fade_in.mp4", "in.mp4"}],
        output <- [input, "./" <> input],
        overwrite <- [false, true] do
      test "is left intact when #{output} is the output path for the input #{input}, with overwrite: #{overwrite}" do
        in_temporary_dir(fn ->
          fixture = Path.join([__DIR__, "fixtures", unquote(fixture)])
          input = unquote(input)
          opts = [output_path: unquote(output), overwrite: unquote(overwrite)]
          File.cp!(fixture, input)

          assert {:error, {_, _}} = Thumbnex.ExtractFrame.single_frame(input, 0, opts)
          assert {:error, {_, _}} = Thumbnex.ExtractFrame.multiple_frames(input, 2, 1, opts)
          assert File.read!(input) == File.read!(fixture)
        end)
      end
    end

    for {link_type, link_fun} <- [{"symlink", :ln_s!}, {"hard link", :ln!}],
        overwrite <- [false, true] do
      test "is left intact when the output path is a #{link_type} to the input, with overwrite: #{overwrite}" do
        in_temporary_dir(fn ->
          File.cp!(@fixture_video, "in.mp4")
          apply(File, unquote(link_fun), ["in.mp4", "link.gif"])
          opts = [output_path: "link.gif", overwrite: unquote(overwrite)]

          assert {:error, {single_message, 1}} = Thumbnex.ExtractFrame.single_frame("in.mp4", 0, opts)
          assert single_message =~ "is the input file"
          assert {:error, {multiple_message, 1}} = Thumbnex.ExtractFrame.multiple_frames("in.mp4", 2, 1, opts)
          assert multiple_message =~ "is the input file"
          assert File.read!("in.mp4") == File.read!(@fixture_video)
        end)
      end
    end

    test "is not mistaken for the input when the output path has \"..\" after a symlink to a directory" do
      in_temporary_dir(fn ->
        File.mkdir_p!("releases/42")
        File.ln_s!("releases/42", "current")
        File.cp!(@fixture_gif, "cat.gif")
        path = "current/../cat.gif"

        assert {:ok, ^path} = Thumbnex.ExtractFrame.single_frame("cat.gif", 0, output_path: path)
        assert %{format: "gif", frame_count: 1} = "releases/cat.gif" |> Mogrify.open() |> Mogrify.verbose()

        opts = [output_path: path, overwrite: true]
        assert {:ok, ^path} = Thumbnex.ExtractFrame.multiple_frames("cat.gif", 2, 1, opts)
        assert %{format: "gif", frame_count: 2} = "releases/cat.gif" |> Mogrify.open() |> Mogrify.verbose()

        assert File.read!("cat.gif") == File.read!(@fixture_gif)
      end)
    end
  end

  describe "an output path with a pattern, where a single file is needed" do
    for {path, directory} <- [{"out-%d.png", "."}, {"out-%d.webp", "."}, {"dir-%d/out.png", "dir-1"}] do
      test "is an error for single_frame/3 with #{path}" do
        in_temporary_dir(fn ->
          File.mkdir_p!(unquote(directory))
          before = File.ls!()

          assert {:error, {message, 1}} =
                   Thumbnex.ExtractFrame.single_frame(@fixture_video, 0, output_path: unquote(path))

          assert message =~ "contains \"%d\""
          assert File.ls!() == before
          assert File.ls!(unquote(directory)) -- before == []
        end)
      end
    end

    test "is an error for create_thumbnail/3 with a :format that differs from the extension" do
      in_temporary_dir(fn ->
        assert {:error, {message, 1}} = Thumbnex.create_thumbnail(@fixture_video, "thumb-%d.jpg", format: "png")
        assert message =~ "contains \"%d\""
        assert File.ls!() == []
      end)
    end

    for {function, path, pattern} <- [
          {"single_frame/3", "my%20dog.png", "%20d"},
          {"create_thumbnail/3", "thumb-%d.png", "%d"},
          {"create_thumbnail/3", "thumb-%03d.png", "%03d"},
          {"create_thumbnail/3", "my%20dog-%d.png", "%d"},
          {"create_thumbnail/3", "100%off.png", "%o"},
          {"animated_gif_thumbnail/3", "thumb-%d.gif", "%d"},
          {"animated_gif_thumbnail/3", "thumb-%03x.gif", "%03x"}
        ] do
      test "is an error for #{function} with #{path}" do
        in_temporary_dir(fn ->
          path = unquote(path)

          result =
            case unquote(function) do
              "single_frame/3" -> Thumbnex.ExtractFrame.single_frame(@fixture_video, 0, output_path: path)
              "create_thumbnail/3" -> Thumbnex.create_thumbnail(@fixture_video, path)
              "animated_gif_thumbnail/3" -> Thumbnex.animated_gif_thumbnail(@fixture_video, path)
            end

          assert {:error, {message, 1}} = result
          assert message =~ "must name a single file, but it contains \"#{unquote(pattern)}\""
          assert File.ls!() == []
        end)
      end
    end

    test "is an error for create_thumbnail/3 when the pattern is in the current directory's name" do
      in_temporary_dir(fn ->
        File.mkdir!("dir-%d")

        File.cd!("dir-%d", fn ->
          assert {:error, {message, 1}} = Thumbnex.create_thumbnail(@fixture_video, "out.png")
          assert message =~ "must name a single file"
          assert File.ls!() == []
        end)

        assert File.ls!() == ["dir-%d"]
      end)
    end

    test "is an error for single_frame/3 with a URL" do
      in_temporary_dir(fn ->
        opts = [output_path: "http://localhost/my%20dog.png"]

        assert {:error, {message, 1}} = Thumbnex.ExtractFrame.single_frame(@fixture_video, 0, opts)
        assert message =~ "must name a single file"
        assert File.ls!() == []
      end)
    end

    for path <- [
          "my%20dog.gif",
          "my%20dog.mp4",
          "my%20dog.apng",
          "my%20big%20dog.png",
          "my%20dog%20days.webp",
          "dir-%d/my%20dog.webp",
          "dir-%d/my%20big.png",
          "50%off/out.png",
          "100%%.png",
          "cat%[w].png"
        ] do
      test "is not found in #{path}, which single_frame/3 writes" do
        in_temporary_dir(fn ->
          path = unquote(path)
          File.mkdir_p!(Path.dirname(path))

          assert {:ok, ^path} = Thumbnex.ExtractFrame.single_frame(@fixture_video, 0, output_path: path)
          assert File.ls!(Path.dirname(path)) == [Path.basename(path)]
          assert File.ls!() == [hd(Path.split(path))]
        end)
      end
    end

    for path <- ["my%20big.png", "100%%.png", "cat%[w].png"] do
      test "is not found in #{path}, which single_frame/3 overwrites" do
        in_temporary_dir(fn ->
          path = unquote(path)
          File.write!(path, "old")
          opts = [output_path: path, overwrite: true]

          assert {:ok, ^path} = Thumbnex.ExtractFrame.single_frame(@fixture_video, 0, opts)
          assert File.ls!() == [path]
          assert image_format(path) == "png"
        end)
      end
    end

    for path <- [
          "50%.png",
          "cat%5B1%5D.png",
          "my%20dog.png",
          "my%20docs/out.png",
          "100%%.png",
          "100%%d.png",
          "cat%[w].png",
          "cat%5[w].png"
        ] do
      test "is not found in #{path}, which create_thumbnail/3 writes" do
        in_temporary_dir(fn ->
          path = unquote(path)

          assert :ok = Thumbnex.create_thumbnail(@fixture_video, path)
          assert Path.wildcard("**") == Enum.uniq([hd(Path.split(path)), path])
          assert image_format(path) == "png"
        end)
      end
    end

    for path <- ["my%20dog.gif", "my%20dog", "100%%.gif", "cat%[w].gif", "sale 2.5%"] do
      test "is not found in #{path}, which animated_gif_thumbnail/3 writes" do
        in_temporary_dir(fn ->
          assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, unquote(path))
          assert File.ls!() == [unquote(path)]

          # Copy the file, because Mogrify would expand some of these names
          File.cp!(unquote(path), "copy.gif")
          assert %{format: "gif", frame_count: 4} = "copy.gif" |> Mogrify.open() |> Mogrify.verbose()
        end)
      end
    end

    for {path, files} <- [
          {"out.jpg", ["out-0.jpg", "out-1.jpg", "out-2.jpg"]},
          {"my%20dog.jpg", ["my%20dog-0.jpg", "my%20dog-1.jpg", "my%20dog-2.jpg"]},
          {"50%.png", ["50%-0.png", "50%-1.png", "50%-2.png"]},
          {"my%20docs/out.jpg", ["out-0.jpg", "out-1.jpg", "out-2.jpg"]}
        ] do
      test "is not found in #{path}, where animated_gif_thumbnail/3 writes one file per frame" do
        in_temporary_dir(fn ->
          path = unquote(path)

          assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, path, frame_count: 3)
          assert path |> Path.dirname() |> File.ls!() |> Enum.sort() == unquote(files)
        end)
      end
    end

    for ext <- [".jps", ".shtml"] do
      test "is not found in my%20dog#{ext}, where animated_gif_thumbnail/3 writes the same files as for out#{ext}" do
        in_temporary_dir(fn ->
          ext = unquote(ext)

          # Compare with the files for "out", because their numbering depends on the ImageMagick version
          assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, "out" <> ext, frame_count: 3)
          expected = File.ls!() |> Enum.map(&String.replace_prefix(&1, "out", "my%20dog")) |> Enum.sort()

          assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, "my%20dog" <> ext, frame_count: 3)
          assert Path.wildcard("my*") |> Enum.sort() == expected
        end)
      end
    end

    for name <- ["my%20dog", "sale 5%"], ext <- [".jpg.gz", ".jpg.bz2"] do
      test "is not found in #{name}#{ext}, where animated_gif_thumbnail/3 writes the same files as for out#{ext}" do
        in_temporary_dir(fn ->
          {name, ext} = {unquote(name), unquote(ext)}
          read_files = fn prefix -> for file <- Path.wildcard(prefix <> "*"), do: {file, File.read!(file)} end

          assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, "out" <> ext, frame_count: 3)
          expected = for {file, content} <- read_files.("out"), do: {String.replace_prefix(file, "out", name), content}
          assert length(expected) >= 3

          assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, name <> ext, frame_count: 3)
          assert read_files.(name) == expected
        end)
      end
    end

    test "is not found in my%20dog.jpg.gz, which animated_gif_thumbnail/3 writes for a single frame" do
      in_temporary_dir(fn ->
        assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, "my%20dog.jpg.gz", frame_count: 1)
        assert File.ls!() == ["my%20dog.jpg.gz"]
        assert <<0xFF, 0xD8, 0xFF, _::binary>> = "my%20dog.jpg.gz" |> File.read!() |> :zlib.gunzip()
      end)
    end

    test "is not found in x%20/.jpg.gz, which animated_gif_thumbnail/3 writes as a compressed GIF" do
      in_temporary_dir(fn ->
        assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, "x%20/.jpg.gz", frame_count: 3)
        assert File.ls!("x%20") == [".jpg.gz"]
        assert <<"GIF8", _::binary>> = "x%20/.jpg.gz" |> File.read!() |> :zlib.gunzip()
      end)
    end

    test "is not found in my%20dog.jpg, which animated_gif_thumbnail/3 writes for a single frame" do
      in_temporary_dir(fn ->
        assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, "my%20dog.jpg", frame_count: 1)
        assert File.ls!() == ["my%20dog.jpg"]
        assert image_format("my%20dog.jpg") == "jpeg"
      end)
    end

    for path <- ["my%20dog.gif", "my%20dog.tiff", "my%20dog.gif.gz"] do
      test "is not found in #{path}, which animated_gif_thumbnail/3 writes if the temporary directory contains \"%\"" do
        in_temporary_dir(fn ->
          in_empty_tmpdir("50%", fn tmpdir ->
            assert :ok = Thumbnex.animated_gif_thumbnail(@fixture_video, unquote(path), frame_count: 3)
            assert File.ls!() == [unquote(path)]
            assert File.ls!(tmpdir) == []

            # Rename the file, because ImageMagick would replace a "%" in the path
            File.rename!(unquote(path), "frames")
            assert {"xxx", 0} = System.cmd("identify", ["-format", "x", "frames"])
          end)
        end)
      end
    end

    for ext <- [".html", ".mpc", ".html.gz", ".mpc.gz"] do
      test "is not found in my%20dog#{ext}, where animated_gif_thumbnail/3 rejects output in several files" do
        in_temporary_dir(fn ->
          path = "my%20dog#{unquote(ext)}"

          in_empty_tmpdir(fn tmpdir ->
            for frame_count <- [1, 3] do
              assert {:error, {message, 1}} =
                       Thumbnex.animated_gif_thumbnail(@fixture_video, path, frame_count: frame_count)

              assert message =~ "could not write"
              assert message =~ "writes #{unquote(ext)} output as several files"
            end

            assert File.ls!(tmpdir) == []
          end)

          # Ignore "thumbnail_map.shtml", which ImageMagick writes to the current directory for every HTML page
          assert Path.wildcard("my*") == []
        end)
      end
    end

    for {path, blocked} <- [{"my%20dog.gif", "my%20dog.gif"}, {"my%20dog.jpg", "my%20dog-1.jpg"}] do
      test "is not found in #{path}, where animated_gif_thumbnail/3 leaves no temporary files after an error" do
        in_temporary_dir(fn ->
          File.mkdir!(unquote(blocked))

          in_empty_tmpdir(fn tmpdir ->
            assert {:error, {message, 1}} = Thumbnex.animated_gif_thumbnail(@fixture_video, unquote(path))
            assert message =~ "could not write"
            assert message =~ unquote(blocked)
            assert File.ls!(tmpdir) == []
          end)
        end)
      end
    end
  end

  describe "a time offset past the end of the video" do
    for ext <- [".png", ".jpg"] do
      test "single_frame/3 returns an error for #{ext} output" do
        in_temporary_dir(fn ->
          assert {:error, {output, status}} =
                   Thumbnex.ExtractFrame.single_frame(@fixture_video, 1000, output_path: "out#{unquote(ext)}")

          assert is_binary(output)
          assert is_integer(status)
        end)
      end

      test "create_thumbnail/3 returns an error for #{ext} output" do
        in_temporary_dir(fn ->
          assert {:error, {output, status}} =
                   Thumbnex.create_thumbnail(@fixture_video, "out#{unquote(ext)}", time_offset: 1000)

          assert is_binary(output)
          assert is_integer(status)
        end)
      end
    end
  end

  describe "Thumbnex.ExtractFrame.multiple_frames/4" do
    test "writes a single-frame GIF for a JPEG given as a \"file:\" path" do
      in_temporary_dir(fn ->
        File.cp!(@fixture_image, "cat.jpg")

        assert {:ok, "out.gif"} =
                 Thumbnex.ExtractFrame.multiple_frames("file:cat.jpg", 4, 1, output_path: "out.gif")

        assert %{format: "gif", frame_count: 1} = "out.gif" |> Mogrify.open() |> Mogrify.verbose()
      end)
    end

    for frame_count <- [0, 0.0] do
      test "returns an error for frame_count: #{frame_count}" do
        in_temporary_dir(fn ->
          png_path = write_png("in.png")

          for {input, output} <- [{@fixture_video, "video.gif"}, {png_path, "png.gif"}] do
            assert {:error, {_, _}} =
                     Thumbnex.ExtractFrame.multiple_frames(input, unquote(frame_count), 1, output_path: output)
          end
        end)
      end
    end

    test "numbers the file for a WebP pattern" do
      in_temporary_dir(fn ->
        assert {:ok, "frame-%d.webp"} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 3, 1, output_path: "frame-%d.webp")

        files = File.ls!()
        assert "frame-1.webp" in files
        refute "frame-%d.webp" in files
      end)
    end

    test "writes numbered files for a pattern with a colon in the name" do
      in_temporary_dir(fn ->
        assert {:ok, "12:30-%d.png"} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 3, 1, output_path: "12:30-%d.png")

        assert Enum.sort(File.ls!()) == ["12:30-1.png", "12:30-2.png", "12:30-3.png"]
      end)
    end

    test "raises for an fps that is not a number" do
      in_temporary_dir(fn ->
        args = [@fixture_video, 4, "1", [output_path: "out.gif"]]
        assert_raise FunctionClauseError, fn -> apply(Thumbnex.ExtractFrame, :multiple_frames, args) end
      end)
    end

    test "raises for a frame_count that is not a number" do
      in_temporary_dir(fn ->
        args = [@fixture_image, "4", 1, [output_path: "out.gif"]]
        assert_raise FunctionClauseError, fn -> apply(Thumbnex.ExtractFrame, :multiple_frames, args) end
      end)
    end
  end

  test "animated_gif_thumbnail/3 returns an error for frame_count: 0" do
    in_temporary_dir(fn ->
      png_path = write_png("in.png")

      for input <- [@fixture_video, png_path] do
        assert {:error, {_, _}} = Thumbnex.animated_gif_thumbnail(input, "out.gif", frame_count: 0)
      end
    end)
  end

  describe "a failed extraction" do
    for path <- ["clip-%d.gif", "clip-%d.mp4", "dir-%d/out.gif"] do
      test "leaves no file at #{path}" do
        in_temporary_dir(fn ->
          path = unquote(path)
          File.mkdir_p!(Path.dirname(path))

          assert {:error, {_, _}} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 0, 1, output_path: path)
          assert File.ls!(Path.dirname(path)) == []
        end)
      end
    end

    test "removes the temporary file" do
      in_empty_tmpdir(fn tmpdir ->
        assert {:error, {_, _}} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 0, 1)
        assert File.ls!(tmpdir) == []
      end)
    end

    test "removes the temporary playlist and its segments" do
      in_empty_tmpdir(fn tmpdir ->
        assert {:error, {_, _}} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 0, 1, output_ext: ".m3u8")
        assert File.ls!(tmpdir) == []
      end)
    end

    test "removes the file it created at the caller's output path, so that a retry can write there" do
      in_temporary_dir(fn ->
        assert {:error, {_, _}} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 0, 1, output_path: "out.gif")
        refute File.exists?("out.gif")

        assert {:ok, "out.gif"} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "out.gif")
        assert %{format: "gif", frame_count: 4} = "out.gif" |> Mogrify.open() |> Mogrify.verbose()
      end)
    end

    test "removes the playlist it created at the caller's output path, so that a retry can write there" do
      in_temporary_dir(fn ->
        assert {:error, {_, _}} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 0, 1, output_path: "out.m3u8")
        refute File.exists?("out.m3u8")

        assert {:ok, "out.m3u8"} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "out.m3u8")
        assert File.read!("out.m3u8") =~ "out1.ts"
      end)
    end

    test "removes the .Y image it created at the caller's output path, so that a retry can write there" do
      replace_ffmpeg(~S("$ffmpeg" "$@"; exit 1))

      in_temporary_dir(fn ->
        assert {:error, {_, 1}} = Thumbnex.ExtractFrame.single_frame(@fixture_video, 0, output_path: "out.Y")
        assert Enum.sort(File.ls!()) == ["out.U", "out.V"]

        Application.delete_env(:ffmpex, :ffmpeg_path)
        assert {:ok, "out.Y"} = Thumbnex.ExtractFrame.single_frame(@fixture_video, 0, output_path: "out.Y")
        assert Enum.sort(File.ls!()) == ["out.U", "out.V", "out.Y"]
      end)
    end

    test "removes the file it created for a file URL" do
      in_temporary_dir(fn ->
        assert {:error, {_, _}} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 0, 1, output_path: "file:new.gif")

        assert File.ls!() == []
      end)
    end

    test "keeps a file that was at the caller's output path before the call" do
      in_temporary_dir(fn ->
        File.write!("out.gif", "old")
        opts = [output_path: "out.gif", overwrite: true]

        assert {:error, {_, _}} = Thumbnex.ExtractFrame.single_frame("missing.mp4", 0, opts)
        assert File.read!("out.gif") == "old"
      end)
    end

    test "keeps a symlink that was at the caller's output path before the call" do
      in_temporary_dir(fn ->
        File.ln_s!("target.gif", "link.gif")
        opts = [output_path: "link.gif", overwrite: true]

        assert {:error, {_, _}} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 0, 1, opts)
        assert File.read_link!("link.gif") == "target.gif"
      end)
    end

    test "leaves no file at the caller's output path when it raises" do
      in_temporary_dir(fn ->
        assert_raise Protocol.UndefinedError, fn ->
          Thumbnex.ExtractFrame.single_frame(@fixture_video, {:not, :a_number}, output_path: "out.png")
        end

        assert File.ls!() == []
      end)
    end
  end

  describe "an output path that another call writes to during the extraction" do
    setup do
      # The script stands in for the other call: the script writes the output file and then runs FFmpeg
      replace_ffmpeg(~S(printf other > out.gif; exec "$ffmpeg" "$@"))
    end

    test "is kept when the extraction fails" do
      in_temporary_dir(fn ->
        assert {:error, {_, _}} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 0, 1, output_path: "out.gif")
        assert File.ls!() == ["out.gif"]
        assert File.read!("out.gif") == "other"
      end)
    end

    test "is kept when the extraction succeeds" do
      in_temporary_dir(fn ->
        assert {:error, {message, 1}} =
                 Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, output_path: "out.gif")

        assert message =~ "already exists"
        assert File.ls!() == ["out.gif"]
        assert File.read!("out.gif") == "other"
      end)
    end

    test "is replaced with overwrite: true when the extraction succeeds" do
      in_temporary_dir(fn ->
        opts = [output_path: "out.gif", overwrite: true]

        assert {:ok, "out.gif"} = Thumbnex.ExtractFrame.multiple_frames(@fixture_video, 4, 1, opts)
        assert File.ls!() == ["out.gif"]
        assert %{format: "gif", frame_count: 4} = "out.gif" |> Mogrify.open() |> Mogrify.verbose()
      end)
    end
  end

  describe "a thumbnail that cannot be saved" do
    test "create_thumbnail/3 returns an error and removes the temporary file when the output is a directory" do
      in_temporary_dir(fn ->
        File.mkdir!("out.jpg")

        in_empty_tmpdir(fn tmpdir ->
          assert {:error, {output, status}} = Thumbnex.create_thumbnail(@fixture_video, "out.jpg")
          assert is_binary(output)
          assert status > 0
          assert File.ls!(tmpdir) == []
        end)
      end)
    end

    test "animated_gif_thumbnail/3 returns an error and removes the temporary file when the output is a directory" do
      in_temporary_dir(fn ->
        File.mkdir!("out.gif")

        in_empty_tmpdir(fn tmpdir ->
          assert {:error, {output, status}} = Thumbnex.animated_gif_thumbnail(@fixture_video, "out.gif")
          assert is_binary(output)
          assert status > 0
          assert File.ls!(tmpdir) == []
        end)
      end)
    end

    for path <- ["out.gif", "out.jpg"] do
      test "animated_gif_thumbnail/3 returns the output of ImageMagick when every call fails for #{path}" do
        replace_convert("echo boom; exit 1")

        in_temporary_dir(fn ->
          in_empty_tmpdir(fn tmpdir ->
            assert {:error, {"boom\n", 1}} = Thumbnex.animated_gif_thumbnail(@fixture_video, unquote(path))
            assert File.ls!(tmpdir) == []
          end)
        end)
      end
    end

    test "other failures are raised and the temporary file is removed" do
      in_temporary_dir(fn ->
        File.write!("file", "")

        in_empty_tmpdir(fn tmpdir ->
          assert_raise File.Error, fn -> Thumbnex.create_thumbnail(@fixture_video, "file/out.jpg") end
          assert_raise File.Error, fn -> Thumbnex.animated_gif_thumbnail(@fixture_video, "file/out.gif") end
          assert File.ls!(tmpdir) == []
        end)
      end)
    end
  end

  describe "create_thumbnail/3 output format" do
    for {opts, path, format} <- [
          {[format: "png"], "out.jpg", "png"},
          {[format: "jpg"], "out.png", "jpeg"},
          {[format: ".png"], "out.jpg", "png"},
          {[format: "jpg"], "out", "jpeg"},
          {[], "out.jpg", "jpeg"},
          {[], "out.png", "png"},
          {[], "out", "png"}
        ] do
      test "is #{format} for #{path} with options #{inspect(opts)}" do
        in_temporary_dir(fn ->
          assert :ok = Thumbnex.create_thumbnail(@fixture_video, unquote(path), unquote(opts))
          assert File.ls!() == [unquote(path)]
          assert image_format(unquote(path)) == unquote(format)
        end)
      end
    end

    test "replaces an existing file and keeps its mode" do
      in_temporary_dir(fn ->
        File.write!("out.jpg", "old")
        File.chmod!("out.jpg", 0o640)

        assert :ok = Thumbnex.create_thumbnail(@fixture_video, "out.jpg", format: "png")
        assert image_format("out.jpg") == "png"
        assert Bitwise.band(File.stat!("out.jpg").mode, 0o777) == 0o640
      end)
    end

    test "writes through a symlink at the output path" do
      in_temporary_dir(fn ->
        File.write!("target.jpg", "old")
        File.ln_s!("target.jpg", "link.jpg")

        assert :ok = Thumbnex.create_thumbnail(@fixture_video, "link.jpg", format: "png")
        assert File.read_link!("link.jpg") == "target.jpg"
        assert image_format("target.jpg") == "png"
        assert Enum.sort(File.ls!()) == ["link.jpg", "target.jpg"]
      end)
    end

    test "writes the exact name for a path that ends in \"[1]\"" do
      in_temporary_dir(fn ->
        assert :ok = Thumbnex.create_thumbnail(@fixture_video, "out[1]", format: "jpg")
        assert File.ls!() == ["out[1]"]
        assert image_format("out[1]") == "jpeg"
      end)
    end

    test "keeps a hard link at the output path" do
      in_temporary_dir(fn ->
        File.write!("out.jpg", "old")
        File.ln!("out.jpg", "other.jpg")

        assert :ok = Thumbnex.create_thumbnail(@fixture_video, "out.jpg", format: "png")
        assert File.stat!("out.jpg").inode == File.stat!("other.jpg").inode
        assert image_format("out.jpg") == "png"
        assert File.read!("other.jpg") == File.read!("out.jpg")
      end)
    end

    test "writes into a FIFO at the output path" do
      in_temporary_dir(fn ->
        {_, 0} = System.cmd("mkfifo", ["out.jpg"])
        # Run cat under timeout, so that cat exits if nothing opens the FIFO for writing
        reader = Task.async(fn -> System.cmd("timeout", ["10", "cat", "out.jpg"]) end)
        writer = Task.async(fn -> Thumbnex.create_thumbnail(@fixture_video, "out.jpg", format: "png") end)

        assert :ok = Task.await(writer, 15_000)
        assert {<<0x89, "PNG", _::binary>>, 0} = Task.await(reader, 15_000)
        assert File.lstat!("out.jpg").type == :other
      end)
    end

    test "returns an error and leaves no temporary file when the output is a directory" do
      in_temporary_dir(fn ->
        File.mkdir!("out.jpg")
        File.write!("other.jpg", "old")

        in_empty_tmpdir(fn tmpdir ->
          assert {:error, {output, status}} = Thumbnex.create_thumbnail(@fixture_video, "out.jpg", format: "png")
          assert is_binary(output)
          assert status > 0
          assert File.ls!(tmpdir) == []
        end)

        assert Enum.sort(File.ls!()) == ["other.jpg", "out.jpg"]
        assert File.ls!("out.jpg") == []
        assert File.read!("other.jpg") == "old"
      end)
    end
  end

  describe "an image with a sequence pattern in its path" do
    for {name, path} <- [
          {"%d in the file name", "cat-%d.jpg"},
          {"%03d in the file name", "cat-%03d.png"},
          {"%d in the directory name", "dir-%d/cat.jpg"}
        ] do
      test "with #{name} is read as a single file" do
        in_temporary_dir(fn ->
          path = unquote(path)
          File.mkdir_p!(Path.dirname(path))
          File.cp!(@fixture_image, path)

          in_empty_tmpdir(fn tmpdir ->
            assert {:ok, _} = duration = Thumbnex.Animations.duration(path)
            assert duration == Thumbnex.Animations.duration(@fixture_image)
            assert :ok = Thumbnex.create_thumbnail(path, "out.jpg")
            assert :ok = Thumbnex.animated_gif_thumbnail(path, "out.gif")
            assert File.exists?("out.jpg")
            assert File.exists?("out.gif")
            assert File.ls!(tmpdir) == []
          end)
        end)
      end
    end

    test "that matches several files is read as an image sequence" do
      in_temporary_dir(fn ->
        for n <- 0..2, do: write_png("frame-#{n}.png")

        in_empty_tmpdir(fn tmpdir ->
          assert :ok = Thumbnex.create_thumbnail("frame-%d.png", "out.jpg")
          assert :ok = Thumbnex.animated_gif_thumbnail("frame-%d.png", "out.gif")
          assert File.exists?("out.jpg")
          assert File.exists?("out.gif")
          assert File.ls!(tmpdir) == []
        end)
      end)
    end

    test "that matches no file is not found" do
      in_temporary_dir(fn ->
        assert {:error, :no_such_file} = Thumbnex.Animations.duration("missing-%d.jpg")
        assert {:error, :no_such_file} = Thumbnex.create_thumbnail("missing-%d.jpg", "out.jpg")
      end)
    end
  end

  defp image_format(path) do
    case File.read!(path) do
      <<0x89, "PNG", _::binary>> -> "png"
      <<0xFF, 0xD8, 0xFF, _::binary>> -> "jpeg"
    end
  end

  defp write_png(path) do
    @fixture_image |> Mogrify.open() |> Mogrify.format("png") |> Mogrify.save(path: path)
    Path.expand(path)
  end

  # Write a 320x240 video of a red box that moves from left to right
  defp write_moving_box_video(path, background \\ "color=blue:s=320x240:d=4:r=10") do
    filter =
      "#{background}[background];color=red:s=40x40:d=4:r=10[box];[background][box]overlay=x=t*60:y=100"

    args = ["-v", "error", "-filter_complex", filter, "-c:v", "ffv1", path]
    assert {"", 0} = System.cmd("ffmpeg", args, stderr_to_stdout: true)
  end

  # Return the left, right, top and bottom edge of the red area in each frame, as a viewer shows the frame
  defp box_edges(gif_path, width, height) do
    {pixels, 0} = System.cmd("convert", [gif_path, "-coalesce", "-depth", "8", "rgb:-"])

    for <<frame::binary-size(width * height * 3) <- pixels>> do
      red =
        for {<<r, _g, b>>, index} <- Enum.with_index(for <<pixel::binary-size(3) <- frame>>, do: pixel),
            r > 128 and b < 128,
            do: {rem(index, width), div(index, width)}

      {{left, _}, {right, _}} = Enum.min_max_by(red, &elem(&1, 0))
      {{_, top}, {_, bottom}} = Enum.min_max_by(red, &elem(&1, 1))
      [left, right, top, bottom]
    end
  end

  # Run the shell script `script`, where "$ffmpeg" is the path of FFmpeg, in place of FFmpeg until the test ends
  defp replace_ffmpeg(script) do
    wrapper = Path.join(System.tmp_dir!(), "thumbnex-test-ffmpeg-#{System.unique_integer([:positive])}")
    File.write!(wrapper, "#!/bin/sh\nffmpeg='#{System.find_executable("ffmpeg")}'\n#{script}\n")
    File.chmod!(wrapper, 0o755)
    Application.put_env(:ffmpex, :ffmpeg_path, wrapper)

    on_exit(fn ->
      Application.delete_env(:ffmpex, :ffmpeg_path)
      File.rm(wrapper)
    end)
  end

  # Run the shell script `script`, where "$convert" is the path of ImageMagick's convert, in place of convert until the
  # test ends
  defp replace_convert(script) do
    wrapper = Path.join(System.tmp_dir!(), "thumbnex-test-convert-#{System.unique_integer([:positive])}")
    File.write!(wrapper, "#!/bin/sh\nconvert='#{System.find_executable("convert")}'\n#{script}\n")
    File.chmod!(wrapper, 0o755)
    Application.put_env(:mogrify, :convert_command, path: wrapper)

    on_exit(fn ->
      Application.delete_env(:mogrify, :convert_command)
      File.rm(wrapper)
    end)
  end

  defp in_temporary_dir(fun) do
    dir = Path.join(System.tmp_dir!(), "thumbnex-test-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    File.cd!(dir, fun)
  end

  defp in_empty_tmpdir(name_suffix \\ "", fun) do
    tmpdir = Path.join(System.tmp_dir!(), "thumbnex-test-tmpdir-#{System.unique_integer([:positive])}#{name_suffix}")
    File.mkdir_p!(tmpdir)
    original = System.get_env("TMPDIR")

    on_exit(fn ->
      if original, do: System.put_env("TMPDIR", original), else: System.delete_env("TMPDIR")
      File.rm_rf!(tmpdir)
    end)

    System.put_env("TMPDIR", tmpdir)
    fun.(tmpdir)
  end
end
