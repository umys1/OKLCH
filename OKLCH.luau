local OKLCHModule = {}
OKLCHModule.__index = OKLCHModule

local EPSILON = 1e-8
local PI = math.pi
local DEG_TO_RAD = PI / 180
local RAD_TO_DEG = 180 / PI

-- cache resolution for max-chroma lookup
local CACHE_L_STEPS = 101 -- L quantization (0..100)
local maxChromaCache = {}

local function multiplyMatrix3x3(m, v)
	return {
		m[1] * v[1] + m[2] * v[2] + m[3] * v[3],
		m[4] * v[1] + m[5] * v[2] + m[6] * v[3],
		m[7] * v[1] + m[8] * v[2] + m[9] * v[3]
	}
end

local function srgbToLinearChannel(c)
	if type(c) ~= 'number' then error("srgbToLinearChannel: expected number") end
	if c <= 0.04045 then return c / 12.92 end
	return ((c + 0.055) / 1.055) ^ 2.4
end

local function linearToSrgbChannel(c)
	if type(c) ~= 'number' then error("linearToSrgbChannel: expected number") end
	if c <= 0.0031308 then return 12.92 * c end
	return 1.055 * (c ^ (1 / 2.4)) - 0.055
end

local function clamp(v, lo, hi)
	if v ~= v then return lo end -- NaN guard
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function rgbToLinear(rgb)
	if type(rgb) ~= 'table' then error("rgbToLinear: expected table") end
	return { srgbToLinearChannel(rgb[1] or 0), srgbToLinearChannel(rgb[2] or 0), srgbToLinearChannel(rgb[3] or 0) }
end

local function linearToRgb(linear)
	if type(linear) ~= 'table' then error("linearToRgb: expected table") end
	return { linearToSrgbChannel(linear[1] or 0), linearToSrgbChannel(linear[2] or 0), linearToSrgbChannel(linear[3] or 0) }
end

local function linearSrgbToXyz(linearRgb)
	local m = {
		0.41239079926595934, 0.357584339383878, 0.1804807884018343,
		0.21263900587151027, 0.715168678767756, 0.07219231536073371,
		0.01933081871559182, 0.11919477979462598, 0.9505321522496607
	}
	return multiplyMatrix3x3(m, linearRgb)
end

local function xyzToLinearSrgb(xyz)
	local m = {
		3.2409699419045226, -1.537383177570094, -0.4986107602930034,
		-0.9692436362808796, 1.8759675015077202, 0.04155505740717559,
		0.05563007969699366, -0.20397695888897652, 1.0569715142428786
	}
	return multiplyMatrix3x3(m, xyz)
end

local function xyzToOklab(xyz)
	local lmsMatrix = {
		0.8190224379967030, 0.3619062600528904, -0.1288737815209879,
		0.0329836539323885, 0.9292868615863434, 0.0361446663506424,
		0.0481771893596242, 0.2642395317527308, 0.6335478284694309
	}
	local lms = multiplyMatrix3x3(lmsMatrix, xyz)
	for i = 1, 3 do lms[i] = math.max(lms[i], 0) end
	local lmsG = { lms[1] ^ (1/3), lms[2] ^ (1/3), lms[3] ^ (1/3) }
	local oklabMatrix = {
		0.2104542553, 0.7936177850, -0.0040720468,
		1.9779984951, -2.4285922050, 0.4505937099,
		0.0259040371, 0.7827717662, -0.8086757660
	}
	return multiplyMatrix3x3(oklabMatrix, lmsG)
end

local function oklabToXyz(oklab)
	local l, a, b = oklab[1], oklab[2], oklab[3]
	local lmsG = {
		l + 0.3963377774 * a + 0.2158037573 * b,
		l - 0.1055613458 * a - 0.0638541728 * b,
		l - 0.0894841775 * a - 1.2914855480 * b
	}
	local lms = { lmsG[1] * lmsG[1] * lmsG[1], lmsG[2] * lmsG[2] * lmsG[2], lmsG[3] * lmsG[3] * lmsG[3] }
	local m = {
		1.226879873, -0.557814996, 0.281391040,
		-0.040575741, 1.112286955, -0.071711169,
		-0.076372885, -0.421493484, 1.586924005
	}
	return multiplyMatrix3x3(m, lms)
end

local function oklabToOklch(oklab)
	local l, a, b = oklab[1], oklab[2], oklab[3]
	local c = math.sqrt(a * a + b * b)
	if c < EPSILON then return { l, 0, 0 } end
	local h = math.atan2(b, a) * RAD_TO_DEG
	if h < 0 then h = h + 360 end
	return { l, c, h }
end

local function oklchToOklab(oklch)
	local l, c, h = oklch[1], oklch[2], oklch[3]
	if c < EPSILON then return { l, 0, 0 } end
	local r = h * DEG_TO_RAD
	return { l, c * math.cos(r), c * math.sin(r) }
end

local function inSrgbGamut(rgb)
	return rgb[1] >= -EPSILON and rgb[1] <= 1 + EPSILON
		and rgb[2] >= -EPSILON and rgb[2] <= 1 + EPSILON
		and rgb[3] >= -EPSILON and rgb[3] <= 1 + EPSILON
end

local function oklchToRgbRaw(oklch)
	local oklab = oklchToOklab(oklch)
	local xyz = oklabToXyz(oklab)
	local linear = xyzToLinearSrgb(xyz)
	return linearToRgb(linear)
end

local function rgbToOklch(rgb)
	local linear = rgbToLinear(rgb)
	local xyz = linearSrgbToXyz(linear)
	local oklab = xyzToOklab(xyz)
	return oklabToOklch(oklab)
end

local function maxChromaForLH(L, h)
	local Lk = math.floor(clamp(L, 0, 1) * (CACHE_L_STEPS - 1) + 0.5)
	local Hk = math.floor(((h % 360) + 360) % 360 + 0.5)
	local key = Lk .. '_' .. Hk
	if maxChromaCache[key] then return maxChromaCache[key] end

	local function inGamut(c)
		local rgb = oklchToRgbRaw({ L, c, h })
		return inSrgbGamut(rgb)
	end

	local lo, hi = 0, 1
	if inGamut(hi) then
		local iter = 0
		while inGamut(hi) and iter < 20 do hi = hi * 2; iter = iter + 1 end
	end

	for i = 1, 32 do
		local mid = (lo + hi) / 2
		if inGamut(mid) then lo = mid else hi = mid end
		if hi - lo < 1e-6 then break end
	end

	maxChromaCache[key] = lo
	return lo
end

local function clampToSrgb(oklch)
	local rgb = oklchToRgbRaw(oklch)
	if inSrgbGamut(rgb) then return { oklch[1], oklch[2], oklch[3] }, rgb end

	local lo, hi = 0, oklch[2]
	local bestRgb, bestChroma
	for i = 1, 28 do
		local mid = (lo + hi) / 2
		local candidate = { oklch[1], mid, oklch[3] }
		local candRgb = oklchToRgbRaw(candidate)
		if inSrgbGamut(candRgb) then bestRgb, bestChroma, lo = candRgb, mid, mid else hi = mid end
		if hi - lo < 1e-5 then break end
	end

	if bestRgb then return { oklch[1], bestChroma, oklch[3] }, bestRgb end

	local origL = oklch[1]
	for delta = 0, 0.4, 0.02 do
		for _, sign in ipairs({ -1, 1 }) do
			local newL = clamp(origL + sign * delta, 0, 1)
			local lo2, hi2 = 0, oklch[2]
			local bestRgb2, bestChroma2
			for i = 1, 24 do
				local mid2 = (lo2 + hi2) / 2
				local candidate = { newL, mid2, oklch[3] }
				local candRgb = oklchToRgbRaw(candidate)
				if inSrgbGamut(candRgb) then bestRgb2, bestChroma2, lo2 = candRgb, mid2, mid2 else hi2 = mid2 end
				if hi2 - lo2 < 1e-5 then break end
			end
			if bestRgb2 then return { newL, bestChroma2, oklch[3] }, bestRgb2 end
		end
	end

	local neutral = { oklch[1], 0, oklch[3] }
	return neutral, oklchToRgbRaw(neutral)
end

-- small wrapper type
local OKLCHColor = {}
OKLCHColor.__index = OKLCHColor

function OKLCHColor.new(l, c, h, a)
	a = a or 1
	if type(l) ~= 'number' or type(c) ~= 'number' or type(h) ~= 'number' then
		error("OKLCHColor.new: l, c, h must be numbers")
	end
	return setmetatable({ l = clamp(l, 0, 1), c = math.max(c, 0), h = ((h or 0) % 360 + 360) % 360, a = clamp(a, 0, 1) }, OKLCHColor)
end

function OKLCHColor:toRgb()
	return oklchToRgbRaw({ self.l, self.c, self.h })
end

function OKLCHColor:toColor3()
	local rgb = self:toRgb()
	return Color3.new(clamp(rgb[1], 0, 1), clamp(rgb[2], 0, 1), clamp(rgb[3], 0, 1))
end

local function oklchToOklabVec(oklch)
	return oklchToOklab({ oklch[1], oklch[2], oklch[3] })
end

local function oklabToOklchVec(oklab)
	return oklabToOklch({ oklab[1], oklab[2], oklab[3] })
end

local function mixOklabVec(a, b, t)
	return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function mixOklchNormalized(aColor, bColor, t)
	t = clamp(t, 0, 1)
	local h1, h2 = aColor.h, bColor.h
	local dh = h2 - h1
	if dh > 180 then h1 = h1 + 360 elseif dh < -180 then h2 = h2 + 360 end
	local hMid = (h1 + (h2 - h1) * t) % 360
	local lMid = aColor.l + (bColor.l - aColor.l) * t

	local maxC1 = maxChromaForLH(aColor.l, aColor.h)
	local maxC2 = maxChromaForLH(bColor.l, bColor.h)
	local n1 = (maxC1 > EPSILON) and (aColor.c / maxC1) or 0
	local n2 = (maxC2 > EPSILON) and (bColor.c / maxC2) or 0
	local nMid = n1 + (n2 - n1) * t

	local maxCmid = maxChromaForLH(lMid, hMid)
	local cMid = maxCmid * nMid
	local a = aColor.a + (bColor.a - aColor.a) * t
	return OKLCHColor.new(lMid, cMid, hMid, a)
end

local function mixOklabColors(aColor, bColor, t)
	local aLab = oklchToOklabVec({ aColor.l, aColor.c, aColor.h })
	local bLab = oklchToOklabVec({ bColor.l, bColor.c, bColor.h })
	local mLab = mixOklabVec(aLab, bLab, t)
	local mOklch = oklabToOklchVec(mLab)
	local ma = aColor.a + (bColor.a - aColor.a) * t
	return OKLCHColor.new(mOklch[1], mOklch[2], mOklch[3], ma)
end

function OKLCHColor.mix(aColor, bColor, t, opts)
	opts = opts or {}
	local mode = opts.mode or 'oklch_normalized'
	if mode == 'oklch_normalized' then return mixOklchNormalized(aColor, bColor, t) end
	return mixOklabColors(aColor, bColor, t)
end

local Easing = {
	linear = function(t) return t end,
	smoothstep = function(t) return t * t * (3 - 2 * t) end,
	easeInOutCubic = function(t) if t < 0.5 then return 4 * t * t * t else return 1 - ((-2 * t + 2) ^ 3) / 2 end end
}

local OKLCHGradient = {}
OKLCHGradient.__index = OKLCHGradient

function OKLCHGradient.new(colors, positions, options)
	options = options or {}
	local self = setmetatable({}, OKLCHGradient)
	if type(colors) ~= 'table' or #colors == 0 then error("OKLCHGradient.new: colors must be a non-empty table") end
	self.colors = colors
	self.positions = positions or {}
	if #self.positions == 0 then
		for i = 1, #colors do self.positions[i] = (i - 1) / math.max(#colors - 1, 1) end
	end
	self.options = {
		samples = options.samples or 300,
		equalize = (options.equalize == nil) and true or options.equalize,
		ease = options.ease or 'linear',
		mixMode = options.mixMode or 'oklch_normalized'
	}
	return self
end

function OKLCHGradient:sampleRaw(t)
	t = clamp(t, 0, 1)
	for i = 1, #self.positions - 1 do
		local p1, p2 = self.positions[i], self.positions[i + 1]
		if t <= p2 + EPSILON then
			local localT = (t - p1) / math.max(p2 - p1, EPSILON)
			return OKLCHColor.mix(self.colors[i], self.colors[i + 1], localT, { mode = self.options.mixMode })
		end
	end
	return self.colors[#self.colors]
end

local function oklabDistance(c1, c2)
	local va = oklchToOklabVec({ c1.l, c1.c, c1.h })
	local vb = oklchToOklabVec({ c2.l, c2.c, c2.h })
	return math.sqrt((va[1] - vb[1]) ^ 2 + (va[2] - vb[2]) ^ 2 + (va[3] - vb[3]) ^ 2)
end

function OKLCHGradient:resampleEqualized(steps)
	steps = steps or 16
	local samples = self.options.samples
	local easeFn = Easing[self.options.ease] or Easing.linear

	local ts, colors = {}, {}
	for i = 0, samples do
		local t = i / samples
		local et = easeFn(t)
		ts[#ts + 1] = et
		colors[#colors + 1] = self:sampleRaw(et)
	end

	local dists = { 0 }
	local total = 0
	for i = 2, #colors do
		local va = oklchToOklabVec({ colors[i - 1].l, colors[i - 1].c, colors[i - 1].h })
		local vb = oklchToOklabVec({ colors[i].l, colors[i].c, colors[i].h })
		local dd = math.sqrt((va[1] - vb[1]) ^ 2 + (va[2] - vb[2]) ^ 2 + (va[3] - vb[3]) ^ 2)
		total = total + dd
		dists[i] = total
	end

	if total < EPSILON then
		local out = {}
		for i = 1, steps do out[#out + 1] = colors[1] end
		return out
	end

	local targets = {}
	for i = 0, steps - 1 do targets[#targets + 1] = (i / (steps - 1)) * total end

	local out = {}
	for _, goal in ipairs(targets) do
		local idx = 1
		while idx < #dists and dists[idx + 1] < goal do idx = idx + 1 end
		if idx == #dists then
			out[#out + 1] = colors[#colors]
		else
			local aLen, bLen = dists[idx], dists[idx + 1]
			local localFrac = (bLen - aLen > EPSILON) and ((goal - aLen) / (bLen - aLen)) or 0
			local tA, tB = ts[idx], ts[idx + 1]
			local t = tA + (tB - tA) * localFrac
			out[#out + 1] = self:sampleRaw(t)
		end
	end
	return out
end

function OKLCHGradient:toColorSequence(steps)
	steps = steps or 16
	local colors = self.options.equalize and self:resampleEqualized(steps) or (function()
		local out = {}
		for i = 0, steps - 1 do out[#out + 1] = self:sampleRaw(i / math.max(steps - 1, 1)) end
		return out
	end)()

	local keypoints = {}
	for i = 1, #colors do
		local c = colors[i]
		local mapped, rgb = clampToSrgb({ c.l, c.c, c.h })
		keypoints[#keypoints + 1] = ColorSequenceKeypoint.new((i - 1) / (#colors - 1), Color3.new(clamp(rgb[1], 0, 1), clamp(rgb[2], 0, 1), clamp(rgb[3], 0, 1)))
	end
	return ColorSequence.new(keypoints)
end

function OKLCHModule.gradient(list, positions, options)
	if type(list) ~= 'table' then error("gradient: expected table") end
	local colors = {}

	for i = 1, #list do
		local item = list[i]
		local oklchColor

		if type(item) == 'table' and item.l and item.c and item.h then
			oklchColor = item
		elseif type(item) == 'string' then
			oklchColor = OKLCHModule.fromHex(item)
		elseif type(item) == 'table' and (item.R or item.r or item[1]) then
			oklchColor = OKLCHModule.fromColor3(item)
		else
			error("gradient: unsupported color format at index " .. i)
		end

		colors[#colors + 1] = oklchColor
	end

	return OKLCHGradient.new(colors, positions, options)
end

function OKLCHModule.fromRgb(r, g, b, a)
	if type(r) ~= 'number' or type(g) ~= 'number' or type(b) ~= 'number' then error("fromRgb: r,g,b must be numbers") end
	a = a or 1
	local linear = rgbToLinear({ r, g, b })
	local xyz = linearSrgbToXyz(linear)
	local oklab = xyzToOklab(xyz)
	local oklch = oklabToOklch(oklab)
	return OKLCHColor.new(oklch[1], oklch[2], oklch[3], a)
end

function OKLCHModule.fromColor3(color3, a)
	if type(color3) ~= 'table' and type(color3) ~= 'userdata' then error("fromColor3: expected Color3-like table or userdata") end
	local r = color3.R or color3.r or color3[1]
	local g = color3.G or color3.g or color3[2]
	local b = color3.B or color3.b or color3[3]
	if type(r) ~= 'number' or type(g) ~= 'number' or type(b) ~= 'number' then error("fromColor3: invalid Color3") end
	return OKLCHModule.fromRgb(r, g, b, a)
end

function OKLCHModule.fromHex(hex, a)
	a = a or 1
	local s = tostring(hex or ''):gsub('#', '')
	if s == '' then s = '000000' end
	if #s == 3 then s = s:gsub('(%w)', '%1%1') end
	local r = tonumber(s:sub(1, 2), 16) or 0
	local g = tonumber(s:sub(3, 4), 16) or 0
	local b = tonumber(s:sub(5, 6), 16) or 0
	return OKLCHModule.fromRgb(r / 255, g / 255, b / 255, a)
end

function OKLCHModule.clamp(oklchColor)
	if type(oklchColor) ~= 'table' then error("clampToSrgbColor: expected OKLCHColor-like table") end
	local ok, rgb = clampToSrgb({ oklchColor.l, oklchColor.c, oklchColor.h })
	return OKLCHColor.new(ok[1], ok[2], ok[3], oklchColor.a), Color3.new(clamp(rgb[1], 0, 1), clamp(rgb[2], 0, 1), clamp(rgb[3], 0, 1))
end

function OKLCHModule.new(l, c, h, a) return OKLCHColor.new(l, c, h, a) end

OKLCHModule.OKLCHColor = OKLCHColor
OKLCHModule.OKLCHGradient = OKLCHGradient
OKLCHModule.Easing = Easing

return OKLCHModule
