# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

### 0.7.1 (2026-12-26)

**Note:** Version 0.7.0 had breaking changes. Be sure to scroll down and check the changes for 0.7.0.

* Fixed `Thumbnex.animated_gif_thumbnail/3` writing a GIF to an output path such as `my%20dog.jpg.gz`. It now writes one compressed JPEG per frame, `my%20dog.jpg-0.gz`, `my%20dog.jpg-1.gz` and so on, with the same numbering as for `out.jpg.gz`. (Regression in 0.7.0)
* Fixed `Thumbnex.animated_gif_thumbnail/3` creating a broken animation when `:width`, `:height`, `:max_width` or `:max_height` is set. Moving parts of the video could stay in place or appear at the wrong size.
* Fixed `Thumbnex.animated_gif_thumbnail/3` cropping images when the output is not a GIF, such as `out.jpg` or `out.tiff`. The `:optimize` option now applies only to GIF output.
* Fixed `Thumbnex.animated_gif_thumbnail/3` returning an error for an output path such as `my%20dog.jpg`. It now writes one file per frame, `my%20dog-0.jpg`, `my%20dog-1.jpg` and so on, with the same numbering as for `out.jpg`.
* Fixed `Thumbnex.animated_gif_thumbnail/3` returning an error for an output path such as `sale 2.5%`.
* Fixed `Thumbnex.animated_gif_thumbnail/3` returning an error for an output path such as `my%20dog.gif` when the path of the temporary directory also contains `%`. This happened with ImageMagick 7.
* Fixed `Thumbnex.animated_gif_thumbnail/3` returning `:ok` for an output path such as `my%20dog.html` after writing a page whose image is missing. It now returns an error. For HTML and other formats that ImageMagick writes as several files, use an output path without `%`.

## 0.7.0 (2026-12-26)

* Breaking changes
  * `Thumbnex.ExtractFrame.single_frame/3` and `Thumbnex.ExtractFrame.multiple_frames/4` now return an error when a file already exists at `:output_path`. They used to return `{:ok, path}` without writing anything. Pass `overwrite: true` to replace the file.
  * `Thumbnex.ExtractFrame.single_frame/3` and `Thumbnex.ExtractFrame.multiple_frames/4` now return an error when `:output_path` is a symlink whose target does not exist. They used to create the target. Pass `overwrite: true` to create it.
  * `Thumbnex.create_thumbnail/3`, `Thumbnex.animated_gif_thumbnail/3` and `Thumbnex.ExtractFrame.single_frame/3` now return an error when the output path contains a pattern for a frame number, such as `thumb-%d.png`. They used to report success after writing to a different file name. `Thumbnex.ExtractFrame.single_frame/3` also rejects the `%20d` in `my%20dog.png`, because FFmpeg replaces that pattern too. Use `Thumbnex.ExtractFrame.multiple_frames/4` to write numbered files such as `frame-%d.png`.
  * `Thumbnex.ExtractFrame.single_frame/3` and `Thumbnex.ExtractFrame.multiple_frames/4` now return an error when `:output_path` is the input file. They used to return `{:ok, path}` without writing anything. The `:overwrite` option is ignored in this case because writing output directly to the input file can cause file corruption.
  * `Thumbnex.ExtractFrame.single_frame/3` and `Thumbnex.ExtractFrame.multiple_frames/4` now delete an empty/partial file at `:output_path` when the extraction fails. A file that existed before the call is not removed. Partial output can still remain in some cases: a URL as output path, the segments of an `.m3u8` playlist or `.mpd` manifest, the `.U` and `.V` files of a raw `.Y` image, a numbered output such as `frame-%d.png`, and an existing file or symlink replaced with `overwrite: true`.
  * `Thumbnex.create_thumbnail/3` now applies `:format` regardless of the output path extension. `format: "png"` with `out.jpg` used to write a JPEG. Now it will write a PNG image into the provided `out.jpg` path.
  * `Thumbnex.Animations.duration/1` now returns `{:ok, :no_duration}` for JPEG and TGA images. It used to return `{:ok, 0.04}`.
  * `Thumbnex.animated_gif_thumbnail/3` and `Thumbnex.ExtractFrame.multiple_frames/4` now create a single-frame GIF from a JPEG or TGA image. They used to repeat the image `frame_count` times.

* Enhancements
  * Added an `:overwrite` option to `Thumbnex.ExtractFrame.single_frame/3` and `Thumbnex.ExtractFrame.multiple_frames/4`. It defaults to `false`.
  * Bump ffmpex dependency to 0.12.2.

* Bugfixes
  * Fixed `Thumbnex.create_thumbnail/3` and `Thumbnex.animated_gif_thumbnail/3` writing to a different file name when the output path looks like `my%20dog.png` or `my%20dog.gif`. This behavior varied depending on the ImageMagick version.
  * Fixed `Thumbnex.ExtractFrame.single_frame/3` writing to a different file name when `:output_path` looks like `my%20big.png` or `100%%.png`. This happened with older FFmpeg versions such as 4.4.
  * Fixed `Thumbnex.ExtractFrame.single_frame/3` and `Thumbnex.ExtractFrame.multiple_frames/4` returning an error for an `:output_path` such as `12:30.png` or `a:b.png`.
  * Fixed temporary segment files being left behind when `Thumbnex.ExtractFrame.single_frame/3` or `Thumbnex.ExtractFrame.multiple_frames/4` fails with `output_ext: ".m3u8"`.
  * Fixed issues with unexpected function return values (see Breaking changes).
  * Fixed issues with unexpected output file names (see Breaking changes).
  * Fixed issues with partial output left behind after a failure (see Breaking changes).
  * Fixed issues with functions' behavior deviating from the functions' docs (see Breaking changes).

### 0.6.2 (2026-12-16)

* Fixed `Thumbnex.Gifs.duration/1` to handle a path that starts with `-` or `+`.
* Fixed `Thumbnex.create_thumbnail/3` crashing when `:time_offset` is past the end of the video. Return an error instead.
* Fixed `Thumbnex.ExtractFrame.single_frame/3` returning `:ok` without writing a file when the time offset is past the end of the video. Return an error instead.
* Fixed `Thumbnex.animated_gif_thumbnail/3` and `Thumbnex.ExtractFrame.multiple_frames/4` crashing when `frame_count` is 0. Return an error instead.
* Fixed `Thumbnex.create_thumbnail/3` and `Thumbnex.animated_gif_thumbnail/3` crashing when ImageMagick cannot save the thumbnail. Return an error instead.
* Fixed temporary files being left behind when extracting a frame or saving a thumbnail fails.
* Fixed images with `%d` in their path being rejected as invalid.
* Changed `Thumbnex.ExtractFrame.multiple_frames/4` to raise FunctionClauseError for a `frame_count` or `fps` that is not a number.
* Temporary file names are less likely to collide.
* Bump ffmpex dependency to 0.12.1.

### 0.6.1 (2026-12-15)

* Allow mogrify 0.10.0, while still supporting mogrify 0.9.x.

## 0.6.0 (2026-12-13)

* Fixed `Thumbnex.animated_gif_thumbnail/3` crashing on images that have no duration, such as PNG files. Output a single-frame GIF instead.
* Fixed `Thumbnex.Gifs.duration/1` crashing when the path contains spaces.
* Fixed `Thumbnex.create_thumbnail/3` and `Thumbnex.animated_gif_thumbnail/3` returning an error after writing the thumbnail when the temporary frame file could not be removed.
* Bump ffmpex dependency to 0.12.0.
* Require Elixir 1.15.

### 0.5.1 (2024-06-30)

* Bump ffmpex dependency to 0.11.0.

## 0.5.0 (2024-01-24)

* Breaking changes
  * `Thumbnex.create_thumbnail/3` can now return `{:error, error_output}` instead of crashing. Still returns `:ok` on success. ([#15](https://github.com/talklittle/thumbnex/pull/15))
  * `Thumbnex.animated_gif_thumbnail/3` can return `{:error, {cmd_output, error_status}}` instead of crashing. Still returns `:ok` on success. ([#15](https://github.com/talklittle/thumbnex/pull/15))
  * `Thumbnex.Animations.duration/1` now returns `{:ok, duration}` or `{:ok, :no_duration}` or `{:error, reason}`. ([#15](https://github.com/talklittle/thumbnex/pull/15))
  * `Thumbnex.ExtractFrame.single_frame/3` now returns `{:ok, path}` or `{:error, {cmd_output, error_status}}`. ([#15](https://github.com/talklittle/thumbnex/pull/15))
  * `Thumbnex.ExtractFrame.multiple_frames/4` now returns `{:ok, path}` or `{:error, {cmd_output, error_status}}`. ([#15](https://github.com/talklittle/thumbnex/pull/15))
  * Require Elixir 1.12.

* Enhancements
  * Bump dependency versions. ([#16](https://github.com/talklittle/thumbnex/pull/16))

* Bugfixes
  * Fixed warnings on Elixir 1.16. ([#17](https://github.com/talklittle/thumbnex/pull/17))

## 0.4.0 (2021-11-16)

* Bump ffmpex dependency to 0.9.0.
* Require Elixir 1.9.

### 0.3.6 (2021-11-10)

* Bump ffmpex dependency to 0.8.0.

### 0.3.5 (2021-07-03)

* Bump mogrify dependency to 0.9.0.

### 0.3.4 (2021-05-05)

* Bump dependency versions.

### 0.3.3 (2020-07-09)

* Bump dependency versions.

### 0.3.2 (2019-11-26)

* Fix `Thumbnex.Animations.duration/1` regression.

### 0.3.1 (2019-09-05)

* Bump ffmpex dependency to 0.7.0.
* Bump mogrify dependency to 0.7.3.

## 0.3.0 (2018-03-26)

* Bump ffmpex dependency to 0.5.0.
* Require Elixir 1.4.

### 0.2.4 (2017-07-27)

* Fix Elixir 1.5, Erlang 19 warnings.

### 0.2.3 (2017-01-07)

* Fix Elixir 1.4 warnings.
* Bump mogrify dependency to 0.5.3.

### 0.2.2 (2016-12-03)

* Bump ffmpex dependency to 0.4.0.

### 0.2.1 (2016-09-10)

* Bump ffmpex dependency to 0.3.0.

## 0.2.0 (2016-08-24)

* Added `Thumbnex.animated_gif_thumbnail/3`.

## 0.1.0 (2016-08-17)

* First Thumbnex release.
* Create thumbnail from image or video.
* Specify dimensions, image format, and timestamp.
