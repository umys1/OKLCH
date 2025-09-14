# OKLCH Color Module Documentation

## Overview

The OKLCH Color Module is a comprehensive Lua implementation for working with the OKLCH color space, providing perceptually uniform color manipulation, mixing, and gradient generation capabilities. This module offers superior color interpolation compared to traditional RGB-based approaches, making it ideal for creating smooth, visually appealing color transitions.

## Features

- **Perceptually Uniform Color Space**: Utilizes the OKLCH color model for more natural color transitions
- **Advanced Color Mixing**: Multiple interpolation modes with proper hue handling
- **Gradient Generation**: Create sophisticated gradients with equalized spacing and easing functions  
- **Gamut Mapping**: Intelligent sRGB gamut clamping with chroma reduction and lightness adjustment
- **Format Flexibility**: Support for RGB, Color3, and hexadecimal color inputs
- **Performance Optimized**: Cached maximum chroma calculations for improved performance

## Color Spaces

### OKLCH Color Space
OKLCH (OK Lightness, Chroma, Hue) is a perceptually uniform color space that provides:
- **L (Lightness)**: 0.0 (black) to 1.0 (white)
- **C (Chroma)**: 0.0+ (saturation intensity)  
- **H (Hue)**: 0° to 360° (color angle)
- **A (Alpha)**: 0.0 (transparent) to 1.0 (opaque)

## Core Classes

### OKLCHColor

The primary color representation class supporting creation, conversion, and manipulation.

#### Constructor
```lua
OKLCHColor.new(l, c, h, a)
```
- `l`: Lightness (0.0-1.0)
- `c`: Chroma (0.0+)
- `h`: Hue (0°-360°)  
- `a`: Alpha (0.0-1.0, optional, defaults to 1.0)

#### Methods

**`toRgb()`**
```lua
local rgb = color:toRgb() -- Returns {r, g, b} table
```

**`toColor3()`**
```lua
local color3 = color:toColor3() -- Returns Roblox Color3 object
```

**`mix(colorA, colorB, t, options)`**
```lua
local mixed = OKLCHColor.mix(colorA, colorB, 0.5, {
    mode = 'oklch_normalized' -- or 'oklab'
})
```

### OKLCHGradient

Advanced gradient generation with perceptual color spacing and easing support.

#### Constructor
```lua
OKLCHGradient.new(colors, positions, options)
```
- `colors`: Array of OKLCHColor objects
- `positions`: Array of position values (0.0-1.0, optional)
- `options`: Configuration table (optional)

#### Options
```lua
{
    samples = 300,              -- Gradient resolution
    equalize = true,            -- Enable perceptual equalization
    ease = 'linear',           -- Easing function ('linear', 'smoothstep', 'easeInOutCubic')
    mixMode = 'oklch_normalized' -- Color mixing mode
}
```

#### Methods

**`toColorSequence(steps)`**
```lua
local colorSeq = gradient:toColorSequence(16) -- Returns Roblox ColorSequence
```

**`sampleRaw(t)`**
```lua  
local color = gradient:sampleRaw(0.5) -- Sample at position t (0.0-1.0)
```

## Module Functions

### Color Creation

**`fromRgb(r, g, b, a)`**
```lua
local color = OKLCHModule.fromRgb(0.8, 0.2, 0.4, 1.0)
```

**`fromColor3(color3, a)`**
```lua  
local color = OKLCHModule.fromColor3(Color3.new(0.8, 0.2, 0.4), 1.0)
```

**`fromHex(hex, a)`**
```lua
local color = OKLCHModule.fromHex("#CC3366", 1.0)
local color = OKLCHModule.fromHex("C36") -- 3-digit hex support
```

**`new(l, c, h, a)`**
```lua
local color = OKLCHModule.new(0.7, 0.15, 320, 1.0)
```

### Gradient Creation

**`gradient(colors, positions, options)`**
```lua
local grad = OKLCHModule.gradient({
    "#FF0000",  -- Red
    "#00FF00",  -- Green  
    "#0000FF"   -- Blue
}, nil, {
    equalize = true,
    ease = 'smoothstep'
})
```

### Color Processing

**`clamp(oklchColor)`**
```lua
local clamped, color3 = OKLCHModule.clamp(outOfGamutColor)
-- Returns: clamped OKLCH color and corresponding Color3
```

## Advanced Usage Examples

### Creating a Sunset Gradient
```lua
local sunsetGradient = OKLCHModule.gradient({
    OKLCHModule.fromHex("#FFD700"), -- Golden
    OKLCHModule.fromHex("#FF6B35"), -- Orange
    OKLCHModule.fromHex("#C21807"), -- Deep Red
    OKLCHModule.fromHex("#2C1810")  -- Dark Brown
}, {0.0, 0.3, 0.7, 1.0}, {
    equalize = true,
    ease = 'easeInOutCubic',
    samples = 500
})

local colorSequence = sunsetGradient:toColorSequence(32)
```

### Color Mixing with Proper Hue Interpolation
```lua
local blue = OKLCHModule.fromHex("#0066CC")
local yellow = OKLCHModule.fromHex("#FFCC00") 

-- Normalized mixing (recommended)
local mixed = OKLCHColor.mix(blue, yellow, 0.5, {
    mode = 'oklch_normalized'
})

-- Direct Oklab interpolation  
local mixedLab = OKLCHColor.mix(blue, yellow, 0.5, {
    mode = 'oklab'
})
```

### Dynamic Color Adjustment
```lua
local baseColor = OKLCHModule.fromHex("#3366CC")

-- Increase saturation
local saturated = OKLCHModule.new(baseColor.l, baseColor.c * 1.5, baseColor.h)

-- Adjust lightness
local lighter = OKLCHModule.new(baseColor.l * 1.2, baseColor.c, baseColor.h)

-- Shift hue  
local shifted = OKLCHModule.new(baseColor.l, baseColor.c, baseColor.h + 30)

-- Ensure all colors are in sRGB gamut
local clampedSat = OKLCHModule.clamp(saturated)
local clampedLight = OKLCHModule.clamp(lighter)  
local clampedShift = OKLCHModule.clamp(shifted)
```

## Technical Implementation

### Color Space Transformations
The module implements a complete transformation pipeline:
1. **sRGB ↔ Linear RGB**: Gamma correction handling
2. **Linear RGB ↔ XYZ**: CIE XYZ color space conversion
3. **XYZ ↔ Oklab**: Perceptual color space transformation
4. **Oklab ↔ OKLCH**: Cartesian to cylindrical coordinate conversion

### Gamut Mapping Strategy
When colors fall outside the sRGB gamut, the module employs a sophisticated clamping strategy:
1. **Chroma Reduction**: Primary strategy reducing saturation while preserving hue
2. **Lightness Adjustment**: Secondary strategy when chroma reduction fails
3. **Graceful Fallback**: Converts to neutral gray as last resort

### Performance Optimizations
- **Chroma Caching**: Pre-computed maximum chroma values for common L/H combinations
- **Binary Search**: Efficient gamut boundary detection
- **Epsilon Handling**: Robust numerical stability for edge cases

## Best Practices

### Color Mixing
- Use `oklch_normalized` mode for most applications as it provides better perceptual uniformity
- Consider the perceptual impact when mixing colors with large hue differences
- Always clamp colors after mathematical operations to ensure sRGB compatibility

### Gradient Creation  
- Enable equalization for perceptually uniform color distributions
- Use appropriate easing functions to match your visual intent
- Consider the number of samples based on your performance requirements

### Performance Considerations
- Cache frequently used colors to avoid repeated conversions
- Use appropriate gradient sample counts (300 is usually sufficient)
- Consider the trade-off between quality and performance for real-time applications

## Compatibility

This module is designed for Lua environments and specifically tested with:
- **Roblox Studio**: Full Color3 and ColorSequence integration
- **Standard Lua**: Core color manipulation functionality
- **LuaJIT**: Optimized performance on compatible runtimes

## Mathematical Foundation

The OKLCH color space is based on the Oklab color space, which was designed to be more perceptually uniform than alternatives like LAB or LUV. The transformation matrices and algorithms implement the latest research in perceptual color science, providing:

- Better hue linearity
- Improved chroma uniformity  
- More predictable lightness behavior
- Superior color difference metrics

This makes OKLCH ideal for applications requiring high-quality color interpolation, such as UI gradients, data visualization, and artistic color manipulation.