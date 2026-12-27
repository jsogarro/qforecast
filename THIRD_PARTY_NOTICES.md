# Third-party notices

qforecast is a q/kdb+ port of the algorithms of the Python libraries below. It contains no Python code from them; its tests compare against fixtures that the scripts in `test/reference/` generate by running the pinned versions listed in `test/reference/requirements.lock`.

| Library | Version | Licence | Source |
|---|---|---|---|
| statsforecast | 2.1.1 | Apache License 2.0 | <https://github.com/Nixtla/statsforecast> |
| mlforecast | 1.1.0 | Apache License 2.0 | <https://github.com/Nixtla/mlforecast> |
| hierarchicalforecast | 1.5.3 | Apache License 2.0 | <https://github.com/Nixtla/hierarchicalforecast> |
| utilsforecast | 0.2.17 | Apache License 2.0 | <https://github.com/Nixtla/utilsforecast> |
| prophet | 1.6.0 | MIT License, Copyright (c) Facebook, Inc. and its affiliates | <https://github.com/facebook/prophet> |

The Apache License 2.0 text is at <https://www.apache.org/licenses/LICENSE-2.0>. None of the four Nixtla repositories ships a `NOTICE` file.

The MIT licence of prophet:

> Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
